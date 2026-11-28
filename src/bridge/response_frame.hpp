#pragma once

#include "json.hpp"
#include <algorithm>
#include <string>
#include <vector>

namespace bridge {
inline constexpr std::size_t max_frame = 4 * 1024 * 1024;

inline bool checkpoint_fact(const std::string& key) {
    return key == "saved" || key == "slot" || key == "name" || key == "checkpoint" ||
        key == "reloaded" || key == "topology" || key == "checkpoint_id" || key == "save_operation_id";
}

// Payload bytes in dump() with ensure_ascii=false, excluding surrounding quotes.
inline std::size_t escaped_prefix(const std::string& value, std::size_t budget) {
    std::size_t i = 0;
    while (i < value.size()) {
        const unsigned char c = value[i];
        const std::size_t width = c < 0x80 ? 1 : c < 0xe0 ? 2 : c < 0xf0 ? 3 : 4;
        auto bytes = width;
        if (c == '"' || c == '\\' || c == '\b' || c == '\f' || c == '\n' || c == '\r' || c == '\t') bytes = 2;
        else if (c < 0x20) bytes = 6;
        if (bytes > budget) break;
        budget -= bytes;
        i += width;
    }
    return i;
}

// Keep the primary rejection text first, then its fields, then the newest
// chronological suffix of messages. Include the full JSON-RPC envelope in the budget.
inline std::string response_frame(nlohmann::json reply, std::size_t budget = max_frame) {
    using json = nlohmann::json;
    auto frame = reply.dump();
    if (frame.size() <= budget) return frame;

    const bool failed = reply.contains("error");
    auto& body = reply.at(failed ? "error" : "result");
    const auto oversized = [&]() {
        json recovery = {{"truncated", true}};
        const json& metadata = failed && body.contains("data") ? body.at("data") : body;
        if (metadata.contains("operation_id")) {
            recovery["operation_id"] = metadata.at("operation_id");
            recovery["effect"] = metadata.value("effect", "") == "partial" ? "partial" : "unknown";
            if (recovery["effect"] == "partial") {
                for (const auto* key : {"main_road_id","ramp_road_id","restoration"})
                    if (metadata.contains(key) && metadata.at(key).dump().size() <= 256) recovery[key] = metadata.at(key);
            }
        }
        if (metadata.is_object())
            for (auto it = metadata.begin(); it != metadata.end(); ++it)
                if (checkpoint_fact(it.key()) && it.value().dump().size() <= 256) recovery[it.key()] = it.value();
        return json{{"jsonrpc", "2.0"}, {"id", reply.at("id").is_number_integer() ? reply.at("id") : json(nullptr)},
            {"error", {{"code", "E_INTERNAL"}, {"message", "桥接响应超出帧长限制"}, {"data", recovery}}}}.dump();
    };
    if (!body.is_object() || (body.contains("data") && !body["data"].is_object())) return oversized();
    auto& data = body["data"];
    data["truncated"] = true;
    auto& owner = failed ? data : body;
    const char* key = failed ? "messages" : "game_messages";
    json records = json::array();
    if (owner.contains(key) && owner.at(key).is_array()) {
        records.swap(owner[key]);
    }

    // Reserve the metadata, including the empty JSON string quotes, before
    // distributing space to variable-length text. The inputs were valid UTF-8 in dump().
    struct Field { json* slot; std::string value; };
    std::vector<Field> fields;
    auto reserve = [&](json& object, const char* name) {
        if (object.contains(name) && object.at(name).is_string()) {
            auto& slot = object.at(name);
            std::string value;
            value.swap(slot.get_ref<std::string&>());
            fields.push_back({&slot, std::move(value)});
        }
    };
    if (failed) reserve(body, "message");
    reserve(data, "title");
    reserve(data, "type");
    auto base = reply.dump().size();
    if (failed && base > budget) {
        // An oversized readback must not replace the actual game rejection.
        for (auto it = data.begin(); it != data.end();) {
            const auto& name = it.key();
            if (name == "operation_id" || name == "effect" || name == "truncated" || name == "source" || name == "title" || name == "type" ||
                name == "ok_cancel" || name == "messages" || name == "dialog_action" ||
                (checkpoint_fact(name) && it.value().dump().size() <= 256)) ++it;
            else it = data.erase(it);
        }
        base = reply.dump().size();
    }
    if (base > budget) return oversized();
    auto remaining = budget - base;
    auto fill = [&]() {
        for (auto field = fields.begin(); field != fields.end(); ++field) {
            auto count = escaped_prefix(field->value, remaining);
            if (count < field->value.size()) {
                // When even the primary field must be clipped, leave room for
                // shorter companion fields (e.g. a warning's native type).
                auto budget = remaining;
                const auto share = remaining / (fields.end() - field);
                for (auto other = field + 1; other != fields.end(); ++other)
                    budget -= std::min(share, json(other->value).dump().size() - 2);
                count = escaped_prefix(field->value, budget);
            }
            field->value.resize(count);
            *field->slot = std::move(field->value);
            remaining -= field->slot->dump().size() - 2;
        }
        fields.clear();
    };
    fill();

    json kept = json::array();
    for (auto it = records.rbegin(); it != records.rend(); ++it) {
        const auto comma = kept.empty() ? 0u : 1u;
        const auto size = it->dump().size() + comma;
        if (size <= remaining) {
            remaining -= size;
            kept.push_back(std::move(*it));
            continue;
        }
        reserve(*it, "message");
        reserve(*it, "title");
        reserve(*it, "type");
        const auto skeleton = it->dump().size() + comma;
        if (skeleton <= remaining) {
            remaining -= skeleton;
            fill();
            kept.push_back(std::move(*it));
        }
        break;
    }
    if (!kept.empty()) {
        std::reverse(kept.begin(), kept.end());
        owner[key] = std::move(kept);
    }
    return reply.dump();
}
} // namespace bridge
