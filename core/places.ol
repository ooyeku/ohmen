//! places: the places the weather is shown for: the one in the settings,
//! one for each clock of another zone, and those added with :weather.
//! Each has a key its forecast is kept under. Pure.

use core.config { Config, wants_weather }

/// A place: what it is called, where it is (`()` until it is looked up),
/// the zone it must be in (`""` for any) and the units.
share type WeatherPlace = { name: String, latitude: Float | (), longitude: Float | (), zone: String, units: String }

let SEPARATOR = "|"

/// The key a place's forecast is kept under.
share fn key_of_place(place: WeatherPlace) -> String =
    str.join([place.name, show(place.latitude ?? ""), show(place.longitude ?? ""), place.zone, place.units], SEPARATOR)

/// The place a key names.
share fn place_of_key(key: String) -> WeatherPlace = {
    let parts = str.split(key, SEPARATOR) + ["", "", "", "", ""]
    let number = (text) => unwrap_or(str.parse_float(text), ())
    { name: parts[0], latitude: number(parts[1]), longitude: number(parts[2]), zone: parts[3], units: if parts[4] == "" => "celsius" else => parts[4] }
}

/// The places, the settings' first.
share fn weather_places(config: Config, added: [String]) -> [WeatherPlace] = {
    let weather = config.weather
    let own = if !wants_weather(config) => [] else => [{ name: if weather.place == "" => "Here" else => weather.place, latitude: weather.latitude, longitude: weather.longitude, zone: "", units: weather.units }]
    let named = (name, zone) => { name: str.replace(name, SEPARATOR, " "), latitude: (), longitude: (), zone: zone, units: weather.units }
    let of_clocks = map(filter(config.clocks, (clock) => str.contains(clock.zone, "/")), (clock) => named(clock.label, clock.zone))
    fold(own + of_clocks + map(added, (name) => named(name, "")), [], (kept, place) =>
        if any(kept, (each) => str.to_lower(each.name) == str.to_lower(place.name)) => kept else => kept + [place])
}

/// The city an IANA zone is named for.
share fn city_of_zone(zone: String) -> String = str.replace(last(str.split(zone, "/")) ?? zone, "_", " ")
