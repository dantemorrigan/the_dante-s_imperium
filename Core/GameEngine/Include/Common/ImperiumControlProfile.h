#pragma once

#include <string_view>

// Local input policy only. The profile is not serialized and never checked
// while executing a network message or a replay.
namespace ImperiumControls
{
enum class Profile { Modern, Classic };
enum class Input { Wasd, Pause, Escape, ShiftBuild };
enum class Action { PassThrough, Pan, ToggleMenu, LastRadarEvent, Deselect, QueueBuild };

constexpr Profile parseProfile(std::string_view value)
{
	return value == "classic" ? Profile::Classic : Profile::Modern;
}

constexpr Action action(Profile profile, Input input)
{
	const bool classic = profile == Profile::Classic;
	switch (input)
	{
	case Input::Wasd: return classic ? Action::PassThrough : Action::Pan;
	case Input::Pause: return classic ? Action::LastRadarEvent : Action::ToggleMenu;
	case Input::Escape: return classic ? Action::ToggleMenu : Action::Deselect;
	case Input::ShiftBuild: return classic ? Action::PassThrough : Action::QueueBuild;
	}
	return Action::PassThrough;
}

inline Profile profile = Profile::Modern;

inline Action action(Input input)
{
	return action(profile, input);
}
}
