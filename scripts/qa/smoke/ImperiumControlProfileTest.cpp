#include "Common/ImperiumControlProfile.h"

using namespace ImperiumControls;
static_assert(parseProfile("classic") == Profile::Classic);
static_assert(parseProfile("modern") == Profile::Modern);
static_assert(parseProfile("") == Profile::Modern);
static_assert(parseProfile("invalid") == Profile::Modern);
static_assert(action(Profile::Modern, Input::Wasd) == Action::Pan);
static_assert(action(Profile::Modern, Input::Pause) == Action::ToggleMenu);
static_assert(action(Profile::Modern, Input::Escape) == Action::Deselect);
static_assert(action(Profile::Modern, Input::ShiftBuild) == Action::QueueBuild);
static_assert(action(Profile::Classic, Input::Wasd) == Action::PassThrough);
static_assert(action(Profile::Classic, Input::Pause) == Action::LastRadarEvent);
static_assert(action(Profile::Classic, Input::Escape) == Action::ToggleMenu);
static_assert(action(Profile::Classic, Input::ShiftBuild) == Action::PassThrough);

int main()
{
    if (action(Input::Wasd) != Action::Pan)
        return 1;
    profile = parseProfile("classic");
    return action(Input::Wasd) == Action::PassThrough ? 0 : 1;
}
