// SPDX-License-Identifier: AGPL-3.0-or-later
#include <gdextension_interface.h>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

#include "ocg_duel.h"

using namespace godot;

static void initialize_ocgcore(ModuleInitializationLevel level) {
	if (level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	GDREGISTER_CLASS(OcgDuel);
}

static void uninitialize_ocgcore(ModuleInitializationLevel level) {
}

extern "C" {
GDExtensionBool GDE_EXPORT ocgcore_library_init(GDExtensionInterfaceGetProcAddress p_get_proc_address,
		const GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_initialization) {
	GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);
	init_obj.register_initializer(initialize_ocgcore);
	init_obj.register_terminator(uninitialize_ocgcore);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init_obj.init();
}
}
