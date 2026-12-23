// SPDX-License-Identifier: AGPL-3.0-or-later
#include "ocg_duel.h"

#include <godot_cpp/core/class_db.hpp>

#include "ocgapi.h"

using namespace godot;

void OcgDuel::_bind_methods() {
	ClassDB::bind_static_method("OcgDuel", D_METHOD("get_core_version"), &OcgDuel::get_core_version);
}

Vector2i OcgDuel::get_core_version() {
	int major = 0;
	int minor = 0;
	OCG_GetVersion(&major, &minor);
	return Vector2i(major, minor);
}
