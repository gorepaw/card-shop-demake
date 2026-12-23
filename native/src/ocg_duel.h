// SPDX-License-Identifier: AGPL-3.0-or-later
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/vector2i.hpp>

namespace godot {

// Thin wrapper over ocgapi.h. One OcgDuel == one OCG_Duel.
//
// Planned API (milestone 3), mirroring the C interface 1:1 so game logic stays
// in GDScript:
//   create(seed: int, flags: int, lp: int, hand: int, draw: int) -> int  (OCG_CreateDuel)
//     card data + scripts are pulled through two Callables set beforehand:
//       set_card_reader(Callable(passcode) -> Dictionary)
//       set_script_reader(Callable(name) -> String)
//   add_card(team, duelist, passcode, location, sequence, position)    (OCG_DuelNewCard)
//   start()                                                            (OCG_StartDuel)
//   process() -> int  (END / AWAITING / CONTINUE)                      (OCG_DuelProcess)
//   get_message() -> PackedByteArray                                   (OCG_DuelGetMessage)
//   set_response(PackedByteArray)                                      (OCG_DuelSetResponse)
//   query_field() / query_location(...) -> PackedByteArray             (OCG_DuelQuery*)
// Message parsing lives in GDScript (engine/scripts/duel/), not here.
class OcgDuel : public RefCounted {
	GDCLASS(OcgDuel, RefCounted)

protected:
	static void _bind_methods();

public:
	// Returns the rules engine's (major, minor) API version.
	static Vector2i get_core_version();
};

} // namespace godot
