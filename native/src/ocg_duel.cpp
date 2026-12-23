// SPDX-License-Identifier: AGPL-3.0-or-later
#include "ocg_duel.h"

#include <cstring>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include "common.h"
#include "ocgapi.h"

using namespace godot;

void OcgDuel::_bind_methods() {
	ClassDB::bind_static_method("OcgDuel", D_METHOD("get_core_version"), &OcgDuel::get_core_version);
	ClassDB::bind_static_method("OcgDuel", D_METHOD("get_goat_flags"), &OcgDuel::get_goat_flags);
	ClassDB::bind_method(D_METHOD("set_card_reader", "reader"), &OcgDuel::set_card_reader);
	ClassDB::bind_method(D_METHOD("set_script_reader", "reader"), &OcgDuel::set_script_reader);
	ClassDB::bind_method(D_METHOD("create", "seed", "flags", "lp", "hand", "draw"), &OcgDuel::create);
	ClassDB::bind_method(D_METHOD("destroy"), &OcgDuel::destroy);
	ClassDB::bind_method(D_METHOD("is_created"), &OcgDuel::is_created);
	ClassDB::bind_method(D_METHOD("add_card", "team", "duelist", "code", "controller", "location", "sequence", "position"), &OcgDuel::add_card);
	ClassDB::bind_method(D_METHOD("start"), &OcgDuel::start);
	ClassDB::bind_method(D_METHOD("process"), &OcgDuel::process);
	ClassDB::bind_method(D_METHOD("get_message"), &OcgDuel::get_message);
	ClassDB::bind_method(D_METHOD("set_response", "response"), &OcgDuel::set_response);
	ClassDB::bind_method(D_METHOD("load_script", "source", "name"), &OcgDuel::load_script);
	ClassDB::bind_method(D_METHOD("query_count", "team", "location"), &OcgDuel::query_count);
	ClassDB::bind_method(D_METHOD("query", "flags", "controller", "location", "sequence", "overlay_sequence"), &OcgDuel::query);
	ClassDB::bind_method(D_METHOD("query_location", "flags", "controller", "location"), &OcgDuel::query_location);
	ClassDB::bind_method(D_METHOD("query_field"), &OcgDuel::query_field);
	ClassDB::bind_method(D_METHOD("get_logs"), &OcgDuel::get_logs);
}

OcgDuel::~OcgDuel() {
	destroy();
}

Vector2i OcgDuel::get_core_version() {
	int major = 0;
	int minor = 0;
	OCG_GetVersion(&major, &minor);
	return Vector2i(major, minor);
}

int64_t OcgDuel::get_goat_flags() {
	return (int64_t)(DUEL_MODE_GOAT);
}

// ------------------------------------------------------------------ callbacks
// The core calls these synchronously from inside OCG_* calls on this thread.

void OcgDuel::_read_card(void *payload, uint32_t code, OCG_CardData *data) {
	OcgDuel *self = static_cast<OcgDuel *>(payload);
	std::memset(data, 0, sizeof(OCG_CardData));
	data->code = code;
	Dictionary d;
	if (self->card_reader.is_valid()) {
		Variant v = self->card_reader.call((int64_t)code);
		if (v.get_type() == Variant::DICTIONARY) {
			d = v;
		}
	}
	data->alias = (uint32_t)(int64_t)d.get("alias", 0);
	data->type = (uint32_t)(int64_t)d.get("type", 0);
	data->level = (uint32_t)(int64_t)d.get("level", 0);
	data->attribute = (uint32_t)(int64_t)d.get("attribute", 0);
	data->race = (uint64_t)(int64_t)d.get("race", 0);
	data->attack = (int32_t)(int64_t)d.get("attack", 0);
	data->defense = (int32_t)(int64_t)d.get("defense", 0);
	data->lscale = (uint32_t)(int64_t)d.get("lscale", 0);
	data->rscale = (uint32_t)(int64_t)d.get("rscale", 0);
	data->link_marker = (uint32_t)(int64_t)d.get("link_marker", 0);
	// Zero-terminated setcode list; freed in _read_card_done.
	Array sets = d.get("setcodes", Array());
	uint16_t *setcodes = new uint16_t[sets.size() + 1];
	for (int64_t i = 0; i < sets.size(); i++) {
		setcodes[i] = (uint16_t)(int64_t)sets[i];
	}
	setcodes[sets.size()] = 0;
	data->setcodes = setcodes;
}

void OcgDuel::_read_card_done(void *payload, OCG_CardData *data) {
	delete[] data->setcodes;
	data->setcodes = nullptr;
}

int OcgDuel::_read_script(void *payload, OCG_Duel duel, const char *name) {
	OcgDuel *self = static_cast<OcgDuel *>(payload);
	if (!self->script_reader.is_valid()) {
		return 0;
	}
	String source = self->script_reader.call(String::utf8(name));
	if (source.is_empty()) {
		return 0;
	}
	CharString utf8 = source.utf8();
	return OCG_LoadScript(duel, utf8.get_data(), (uint32_t)utf8.length(), name);
}

void OcgDuel::_log(void *payload, const char *string, int type) {
	OcgDuel *self = static_cast<OcgDuel *>(payload);
	self->logs.append(String::num_int64(type) + ": " + String::utf8(string));
}

// ------------------------------------------------------------------ API

void OcgDuel::set_card_reader(const Callable &reader) {
	card_reader = reader;
}

void OcgDuel::set_script_reader(const Callable &reader) {
	script_reader = reader;
}

int OcgDuel::create(int64_t seed, int64_t flags, int lp, int hand, int draw) {
	destroy();
	OCG_DuelOptions opts;
	std::memset(&opts, 0, sizeof(opts));
	// The core seeds a xoshiro256 generator with four words; derive them
	// from the one seed with splitmix64 so equal seeds replay equal duels.
	uint64_t x = (uint64_t)seed;
	for (int i = 0; i < 4; i++) {
		x += 0x9E3779B97F4A7C15ull;
		uint64_t z = x;
		z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
		z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
		opts.seed[i] = z ^ (z >> 31);
	}
	opts.flags = (uint64_t)flags;
	opts.team1 = { (uint32_t)lp, (uint32_t)hand, (uint32_t)draw };
	opts.team2 = { (uint32_t)lp, (uint32_t)hand, (uint32_t)draw };
	opts.cardReader = &OcgDuel::_read_card;
	opts.payload1 = this;
	opts.scriptReader = &OcgDuel::_read_script;
	opts.payload2 = this;
	opts.logHandler = &OcgDuel::_log;
	opts.payload3 = this;
	opts.cardReaderDone = &OcgDuel::_read_card_done;
	opts.payload4 = this;
	opts.enableUnsafeLibraries = 0;   // scripts are third-party: no io, dofile, loadfile
	int status = OCG_CreateDuel(&duel, &opts);
	if (status != OCG_DUEL_CREATION_SUCCESS) {
		duel = nullptr;
	}
	return status;
}

void OcgDuel::destroy() {
	if (duel != nullptr) {
		OCG_DestroyDuel(duel);
		duel = nullptr;
	}
}

bool OcgDuel::is_created() const {
	return duel != nullptr;
}

void OcgDuel::add_card(int team, int duelist, int64_t code, int controller, int64_t location, int64_t sequence, int64_t position) {
	ERR_FAIL_NULL(duel);
	OCG_NewCardInfo info;
	info.team = (uint8_t)team;
	info.duelist = (uint8_t)duelist;
	info.code = (uint32_t)code;
	info.con = (uint8_t)controller;
	info.loc = (uint32_t)location;
	info.seq = (uint32_t)sequence;
	info.pos = (uint32_t)position;
	OCG_DuelNewCard(duel, &info);
}

void OcgDuel::start() {
	ERR_FAIL_NULL(duel);
	OCG_StartDuel(duel);
}

int OcgDuel::process() {
	ERR_FAIL_NULL_V(duel, OCG_DUEL_STATUS_END);
	return OCG_DuelProcess(duel);
}

static PackedByteArray _bytes(const void *buf, uint32_t len) {
	PackedByteArray out;
	if (buf != nullptr && len > 0) {
		out.resize(len);
		std::memcpy(out.ptrw(), buf, len);
	}
	return out;
}

PackedByteArray OcgDuel::get_message() {
	ERR_FAIL_NULL_V(duel, PackedByteArray());
	uint32_t len = 0;
	void *buf = OCG_DuelGetMessage(duel, &len);
	return _bytes(buf, len);
}

void OcgDuel::set_response(const PackedByteArray &response) {
	ERR_FAIL_NULL(duel);
	OCG_DuelSetResponse(duel, response.ptr(), (uint32_t)response.size());
}

int OcgDuel::load_script(const String &source, const String &name) {
	ERR_FAIL_NULL_V(duel, 0);
	CharString src = source.utf8();
	CharString n = name.utf8();
	return OCG_LoadScript(duel, src.get_data(), (uint32_t)src.length(), n.get_data());
}

int64_t OcgDuel::query_count(int team, int64_t location) {
	ERR_FAIL_NULL_V(duel, 0);
	return OCG_DuelQueryCount(duel, (uint8_t)team, (uint32_t)location);
}

static OCG_QueryInfo _info(int64_t flags, int controller, int64_t location, int64_t sequence, int64_t overlay_sequence) {
	OCG_QueryInfo info;
	info.flags = (uint32_t)flags;
	info.con = (uint8_t)controller;
	info.loc = (uint32_t)location;
	info.seq = (uint32_t)sequence;
	info.overlay_seq = (uint32_t)overlay_sequence;
	return info;
}

PackedByteArray OcgDuel::query(int64_t flags, int controller, int64_t location, int64_t sequence, int64_t overlay_sequence) {
	ERR_FAIL_NULL_V(duel, PackedByteArray());
	uint32_t len = 0;
	OCG_QueryInfo info = _info(flags, controller, location, sequence, overlay_sequence);
	void *buf = OCG_DuelQuery(duel, &len, &info);
	return _bytes(buf, len);
}

PackedByteArray OcgDuel::query_location(int64_t flags, int controller, int64_t location) {
	ERR_FAIL_NULL_V(duel, PackedByteArray());
	uint32_t len = 0;
	OCG_QueryInfo info = _info(flags, controller, location, 0, 0);
	void *buf = OCG_DuelQueryLocation(duel, &len, &info);
	return _bytes(buf, len);
}

PackedByteArray OcgDuel::query_field() {
	ERR_FAIL_NULL_V(duel, PackedByteArray());
	uint32_t len = 0;
	void *buf = OCG_DuelQueryField(duel, &len);
	return _bytes(buf, len);
}

Array OcgDuel::get_logs() {
	Array out = logs.duplicate();
	logs.clear();
	return out;
}
