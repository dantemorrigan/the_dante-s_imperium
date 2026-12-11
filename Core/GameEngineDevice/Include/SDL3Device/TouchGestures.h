// SPDX-License-Identifier: GPL-3.0-only
#pragma once

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>

namespace TouchGestures
{
struct Point
{
	float x = 0;
	float y = 0;
};

inline Point difference(Point a, Point b) { return {a.x - b.x, a.y - b.y}; }
inline Point midpoint(Point a, Point b) { return {(a.x + b.x) * .5f, (a.y + b.y) * .5f}; }

inline float dragSlop(float shortAxis, bool tactical)
{
	// On dense mobile displays GUI taps need more leeway than map drags.
	return std::max(tactical ? 4.0f : 8.0f, shortAxis * (tactical ? .007f : .020f));
}

inline Point groundPanDelta(Point groundUnderPrevious, Point groundUnderCurrent, float maxStep)
{
	Point pan = difference(groundUnderPrevious, groundUnderCurrent);
	const float length = std::hypot(pan.x, pan.y);
	if (!std::isfinite(length) || !std::isfinite(maxStep) || maxStep <= 0.0f)
		return {};
	// A ray close to the horizon can produce a very distant intersection.
	if (length > maxStep) {
		const float scale = maxStep / length;
		pan = {pan.x * scale, pan.y * scale};
	}
	return pan;
}

// Legacy camera scrolling expects 250 game pixels per unit. It is a fallback
// only when the world-space pick rays do not meet the ground plane.
inline Point cameraScrollDelta(Point pan, float pictureWidth, float pictureHeight, int gameWidth, int gameHeight)
{
	if (pictureWidth <= 0 || pictureHeight <= 0 || gameWidth <= 0 || gameHeight <= 0 ||
		!std::isfinite(pan.x) || !std::isfinite(pan.y))
		return {};
	return {-pan.x * gameWidth / (pictureWidth * 250.f), -pan.y * gameHeight / (pictureHeight * 250.f)};
}

struct FingerKey
{
	std::uint64_t device = 0;
	std::uint64_t finger = 0;
	bool operator==(const FingerKey &other) const { return device == other.device && finger == other.finger; }
};

enum class Action { None, Tap, Context, PreviewBox, SelectBox, Camera, Radar };
struct Result
{
	Action action = Action::None;
	Point start;
	Point position;
	Point pan;
	float scale = 1;
};

class Recognizer
{
public:
	void cancel() { *this = {}; }

	void begin(FingerKey key, Point point, std::uint64_t timeNs, bool tactical, float slop, bool radar = false)
	{
		if (find(key) || !valid(point))
			return;
		Contact *contact = nullptr;
		for (auto &candidate : contacts)
			if (!candidate.active) { contact = &candidate; break; }
		if (!contact) { suppress = true; return; }
		*contact = {key, point, tactical && !radar, radar, true};
		if (count++ == 0) {
			start = point;
			sinceNs = timeNs;
			radius = std::max(slop, 1.0f);
			drifted = false;
			movedBeforeHold = false;
			mode = SoloMode::Waiting;
			solo = true;
		} else {
			solo = false;
			if (count != 2 || !contacts[0].tactical || !contacts[1].tactical)
				suppress = true;
		}
	}

	Result motion(FingerKey key, Point point, std::uint64_t timeNs)
	{
		auto *contact = find(key);
		if (!contact || !valid(point))
			return {};
		if (solo && count == 1 && !suppress) {
			const auto previous = contact->p;
			contact->p = point;
			const float travel = distance(start, point);
			if (contact->radar) {
				if (travel > radius)
					drifted = true;
				return drifted ? Result{Action::Radar, start, point, {}, 1} : Result{};
			}
			// A deliberate slow swipe is still a pan, even if it takes longer
			// than the selection dwell to clear the full drag threshold.
			if (mode == SoloMode::Waiting && !held(timeNs, selectionHoldNs) && travel > radius * .5f)
				movedBeforeHold = true;
			if (mode == SoloMode::Waiting && travel > radius) {
				drifted = true;
				if (contact->tactical)
					mode = held(timeNs, selectionHoldNs) && !movedBeforeHold ? SoloMode::Box : SoloMode::Pan;
				if (mode == SoloMode::Pan)
					return {Action::Camera, start, point, difference(point, start), 1};
			}
			if (mode == SoloMode::Pan)
				return {Action::Camera, start, point, difference(point, previous), 1};
			if (mode == SoloMode::Box)
				return {Action::PreviewBox, start, point, {}, 1};
			return {};
		}
		if (count != 2 || suppress) {
			contact->p = point;
			return {};
		}
		const Point oldMid = midpoint(contacts[0].p, contacts[1].p);
		const float oldSpan = distance(contacts[0].p, contacts[1].p);
		contact->p = point;
		const Point newMid = midpoint(contacts[0].p, contacts[1].p);
		const float newSpan = distance(contacts[0].p, contacts[1].p);
		// Avoid an unstable ratio when two points coincide; still allow pan.
		const float minSpan = radius * 2.0f;
		const float scale = oldSpan >= minSpan && newSpan >= minSpan
			? std::clamp(newSpan / oldSpan, .8f, 1.25f) : 1.0f;
		return {Action::Camera, oldMid, newMid, difference(newMid, oldMid), scale};
	}

	Result end(FingerKey key, Point point, std::uint64_t timeNs)
	{
		auto *contact = find(key);
		if (!contact)
			return {};
		Result result;
		if (solo && !suppress && valid(point)) {
			if (contact->radar)
				result = {Action::Radar, start, point, {}, 1};
			else if (mode == SoloMode::Box && distance(start, point) > radius)
				result = {Action::SelectBox, start, point, {}, 1};
			else if (mode == SoloMode::Pan) {
				const Point delta = difference(point, contact->p);
				if (delta.x || delta.y)
					result = {Action::Camera, start, point, delta, 1};
			} else if (mode == SoloMode::Waiting && contact->tactical && distance(start, point) > radius
				&& (!held(timeNs, selectionHoldNs) || movedBeforeHold)) {
				// Android may coalesce a quick swipe directly into the up event.
				result = {Action::Camera, start, point, difference(point, start), 1};
			}
			else if (!drifted && distance(start, point) <= radius)
				result = {held(timeNs, contextHoldNs) && contact->tactical ? Action::Context : Action::Tap,
					start, point, {}, 1};
		}
		contact->active = false;
		if (--count == 0)
			cancel();
		else if (!solo && !suppress && count == 1) {
			// A valid pinch can flow into a one-finger pan. Rebase at the
			// remaining contact; selecting and taps stay disabled until lift.
			for (const auto &remaining : contacts) {
				if (remaining.active) {
					start = remaining.p;
					solo = true;
					drifted = true;
					mode = SoloMode::Pan;
					break;
				}
			}
		} else
			suppress = true; // conflicted/multi-contact gestures must drain
		return result;
	}

private:
	struct Contact
	{
		FingerKey key;
		Point p;
		bool tactical = false;
		bool radar = false;
		bool active = false;
	};

	Contact *find(FingerKey key)
	{
		for (auto &contact : contacts)
			if (contact.active && contact.key == key)
				return &contact;
		return nullptr;
	}
	static bool valid(Point p) { return std::isfinite(p.x) && std::isfinite(p.y); }
	static float distance(Point a, Point b) { return std::hypot(a.x - b.x, a.y - b.y); }
	bool held(std::uint64_t now, std::uint64_t threshold) const
	{
		return now >= sinceNs && now - sinceNs >= threshold;
	}

	enum class SoloMode { Waiting, Pan, Box };
	static constexpr std::uint64_t selectionHoldNs = 250000000;
	static constexpr std::uint64_t contextHoldNs = 400000000;

	std::array<Contact, 8> contacts{};
	unsigned count = 0;
	Point start;
	std::uint64_t sinceNs = 0;
	float radius = 1;
	bool solo = false;
	bool suppress = false;
	bool drifted = false;
	bool movedBeforeHold = false;
	SoloMode mode = SoloMode::Waiting;
};
}
