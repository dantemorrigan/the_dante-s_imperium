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

struct FingerKey
{
	std::uint64_t device = 0;
	std::uint64_t finger = 0;
	bool operator==(const FingerKey &other) const { return device == other.device && finger == other.finger; }
};

enum class Action { None, Tap, Context, PreviewBox, SelectBox, Camera };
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

	void begin(FingerKey key, Point point, std::uint64_t timeNs, bool tactical, float slop)
	{
		if (find(key) || !valid(point))
			return;
		Contact *contact = nullptr;
		for (auto &candidate : contacts)
			if (!candidate.active) { contact = &candidate; break; }
		if (!contact) { suppress = true; return; }
		*contact = {key, point, tactical, true};
		if (count++ == 0) {
			start = point;
			sinceNs = timeNs;
			radius = std::max(slop, 1.0f);
			drifted = false;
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
			if (mode == SoloMode::Waiting && distance(start, point) > radius) {
				drifted = true;
				if (contact->tactical)
					mode = held(timeNs, selectionHoldNs) ? SoloMode::Box : SoloMode::Pan;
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
		return {Action::Camera, {}, {}, difference(newMid, oldMid), scale};
	}

	Result end(FingerKey key, Point point, std::uint64_t timeNs)
	{
		auto *contact = find(key);
		if (!contact)
			return {};
		Result result;
		if (solo && !suppress && valid(point)) {
			if (mode == SoloMode::Box && distance(start, point) > radius)
				result = {Action::SelectBox, start, point, {}, 1};
			else if (mode == SoloMode::Pan)
				result = {Action::Camera, start, point, difference(point, contact->p), 1};
			else if (!drifted && distance(start, point) <= radius)
				result = {held(timeNs, contextHoldNs) && contact->tactical ? Action::Context : Action::Tap,
					start, point, {}, 1};
		}
		contact->active = false;
		if (--count == 0)
			cancel();
		else
			suppress = true; // do not click or re-pair the trailing finger
		return result;
	}

private:
	struct Contact
	{
		FingerKey key;
		Point p;
		bool tactical = false;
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
	SoloMode mode = SoloMode::Waiting;
};
}
