// SPDX-License-Identifier: AGPL-3.0-or-later
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/vector2i.hpp>

#include "ocgapi_types.h"

namespace godot {

// Thin wrapper over ocgapi.h. One OcgDuel == one OCG_Duel. It mirrors the C
// interface so game logic (message parsing, prompts, AI) stays in GDScript
// (engine/scripts/duel/).
//
//   set_card_reader(Callable(code: int) -> Dictionary)
//       keys: code, alias, setcodes (Array[int]), type, level, attribute, race,
//       attack, defense, lscale, rscale, link_marker. {} = unknown card.
//   set_script_reader(Callable(name: String) -> String)
//       returns the Lua source for a script name ("c12345.lua", "utility.lua"),
//       or "" when it doesn't exist.
//   create(seed, flags, lp, hand, draw) -> int     OCG_CreateDuel (0 = success)
//   add_card(team, duelist, code, controller, location, sequence, position)
//   start()                                        OCG_StartDuel
//   process() -> int  (0 END, 1 AWAITING, 2 CONTINUE)
//   get_message() -> PackedByteArray               all pending messages
//   set_response(PackedByteArray)
//   query_count / query / query_location / query_field -> PackedByteArray
//   get_logs() -> Array[String]                    core and script log lines (cleared on read)
class OcgDuel : public RefCounted {
	GDCLASS(OcgDuel, RefCounted)

	OCG_Duel duel = nullptr;
	Callable card_reader;
	Callable script_reader;
	Array logs;

	static void _read_card(void *payload, uint32_t code, OCG_CardData *data);
	static void _read_card_done(void *payload, OCG_CardData *data);
	static int _read_script(void *payload, OCG_Duel duel, const char *name);
	static void _log(void *payload, const char *string, int type);

protected:
	static void _bind_methods();

public:
	~OcgDuel();

	static Vector2i get_core_version();
	static int64_t get_goat_flags();   // DUEL_MODE_GOAT from the pinned core

	void set_card_reader(const Callable &reader);
	void set_script_reader(const Callable &reader);
	int create(int64_t seed, int64_t flags, int lp, int hand, int draw);
	void destroy();
	bool is_created() const;
	void add_card(int team, int duelist, int64_t code, int controller, int64_t location, int64_t sequence, int64_t position);
	void start();
	int process();
	PackedByteArray get_message();
	void set_response(const PackedByteArray &response);
	int load_script(const String &source, const String &name);
	int64_t query_count(int team, int64_t location);
	PackedByteArray query(int64_t flags, int controller, int64_t location, int64_t sequence, int64_t overlay_sequence);
	PackedByteArray query_location(int64_t flags, int controller, int64_t location);
	PackedByteArray query_field();
	Array get_logs();
};

} // namespace godot
