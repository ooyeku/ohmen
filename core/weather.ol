//! weather: Open-Meteo's forecast (no key) read into what the top bar
//! says: the temperature now, the sky in a word or two, and the day's
//! high and low. Pure: no I/O.

/// The weather at a place: now, and the days ahead (`daily[0]` today).
share type Weather = { temperature: Float, code: Int, wind: Float, unit: String, daily: [Map], fetched_at: Int }

let OPEN_METEO_API = "https://api.open-meteo.com/v1/forecast"
let FORECAST_DAYS = 3

// WMO weather codes as words.
let SKY_WORDS = #{
    "0": "Clear", "1": "Mostly clear", "2": "Partly cloudy", "3": "Overcast",
    "45": "Fog", "48": "Fog", "51": "Light drizzle", "53": "Drizzle", "55": "Heavy drizzle",
    "56": "Freezing drizzle", "57": "Freezing drizzle", "61": "Light rain", "63": "Rain", "65": "Heavy rain",
    "66": "Freezing rain", "67": "Freezing rain", "71": "Light snow", "73": "Snow", "75": "Heavy snow",
    "77": "Snow grains", "80": "Showers", "81": "Showers", "82": "Heavy showers", "85": "Snow showers",
    "86": "Snow showers", "95": "Thunderstorm", "96": "Thunderstorm, hail", "99": "Thunderstorm, hail",
}

/// The forecast URL for a place, in `units` (`"celsius"` or
/// `"fahrenheit"`).
share fn forecast_url(latitude: Float, longitude: Float, units: String = "celsius") -> String = {
    let query = http.encode_query({
        latitude: latitude,
        longitude: longitude,
        current: "temperature_2m,weather_code,wind_speed_10m",
        daily: "temperature_2m_max,temperature_2m_min,weather_code",
        timezone: "auto",
        forecast_days: FORECAST_DAYS,
        temperature_unit: units,
    })
    `${OPEN_METEO_API}?${query}`
}

/// Open-Meteo's response read into Weather, or `Err` saying why not.
share fn parse_forecast(text: String, now: Int) -> Result<Weather, String> = {
    let document = json.parse(text)?
    if document.error == true => return Err(show(document.reason ?? "refused"))
    let current = document.current
    if current == () => return Err("no current weather in the response")
    let daily = document.daily ?? {}
    let days = map(enumerate(daily.time ?? []), ((index, date)) => #{
        "date": date,
        "high": to_float(daily.temperature_2m_max[index] ?? 0),
        "low": to_float(daily.temperature_2m_min[index] ?? 0),
        "code": daily.weather_code[index] ?? 0,
    })
    Ok({
        temperature: to_float(current.temperature_2m ?? 0),
        code: current.weather_code ?? 0,
        wind: to_float(current.wind_speed_10m ?? 0),
        unit: show((document.current_units ?? {}).temperature_2m ?? "°C"),
        daily: days,
        fetched_at: now,
    })
}

/// A WMO weather code in words.
share fn sky_words(code: Int) -> String = SKY_WORDS[to_string(code)] ?? "Unsettled"

/// The weather as the top bar says it: `16° Overcast · 18°/9°`.
share fn weather_words(weather: Weather) -> String = {
    let now_part = `${math.round(weather.temperature) |> to_int}° ${sky_words(weather.code)}`
    match first(weather.daily ?? []) {
        () => now_part,
        today => `${now_part} · ${math.round(today.high) |> to_int}°/${math.round(today.low) |> to_int}°`,
    }
}

// ── a place's forecast in full ──────────────────────────────────────

/// An hour of a forecast, and a day.
share type ForecastHour = { time: Int, temperature: Float, rain_chance: Int, rain: Float, wind: Float, code: Int }
share type ForecastDay = { time: Int, high: Float, low: Float, rain: Float, rain_chance: Int, wind: Float, sunrise: Int, sunset: Int, code: Int }

/// A place's weather: what it is called, its offset from UTC, now, the
/// hours and the seven days.
share type PlaceForecast = { name: String, offset: Int, temperature: Float, wind: Float, code: Int, hours: [ForecastHour], days: [ForecastDay] }

/// Where a place is.
share type PlaceFound = { name: String, latitude: Float, longitude: Float }

let PLACE_API = "https://geocoding-api.open-meteo.com/v1/search"
let PLACE_DAYS = 7

/// The search for places called `name`.
share fn place_search_url(name: String) -> String = PLACE_API + "?" + http.encode_query({ name: name, count: 10, format: "json" })

/// The place meant in a search's answer: the first in `zone`, or with
/// no zone to go by the first. `Err` when there is none.
share fn parse_place_search(text: String, zone: String) -> Result<PlaceFound, String> = {
    let places = (json.parse(text)?).results ?? []
    let found = first(filter(places, (place) => zone == "" || place.timezone == zone))
    if found == () => Err("no such place") else => Ok({ name: show(found.name), latitude: to_float(found.latitude), longitude: to_float(found.longitude) })
}

/// A place a search found, with what tells it from others of its name.
share type FoundPlace = { name: String, region: String, country: String, country_code: String, latitude: Float, longitude: Float, zone: String }

/// Every place in a search's answer, the likeliest first.
share fn parse_places(text: String) -> Result<[FoundPlace], String> = {
    let words = (value) => if value == () => "" else => show(value)
    let places = filter((json.parse(text)?).results ?? [], (place) => place.name != () && place.latitude != () && place.longitude != ())
    Ok(map(places, (place) => {
        name: words(place.name), region: words(place.admin1), country: words(place.country), country_code: words(place.country_code),
        latitude: to_float(place.latitude), longitude: to_float(place.longitude), zone: if place.timezone == () => "local" else => words(place.timezone),
    }))
}

/// The forecast of a place in full.
share fn place_forecast_url(latitude: Float, longitude: Float, units: String) -> String = OPEN_METEO_API + "?" + http.encode_query({
    latitude: latitude, longitude: longitude,
    current: "temperature_2m,weather_code,wind_speed_10m",
    hourly: "temperature_2m,precipitation_probability,precipitation,wind_speed_10m,weather_code",
    daily: "temperature_2m_max,temperature_2m_min,precipitation_sum,precipitation_probability_max,wind_speed_10m_max,sunrise,sunset,weather_code",
    timezone: "auto", forecast_days: PLACE_DAYS, timeformat: "unixtime", temperature_unit: units,
})

/// The answer to `place_forecast_url`.
share fn parse_place_forecast(text: String, name: String) -> Result<PlaceForecast, String> = {
    let document = json.parse(text)?
    let (now, hourly, daily) = (document.current, document.hourly, document.daily)
    if now == () || hourly == () || daily == () => return Err(show(document.reason ?? "no forecast in the answer"))
    let number = (values, index) => to_float((values ?? [])[index] ?? 0)
    Ok({
        name: name, offset: document.utc_offset_seconds ?? 0,
        temperature: to_float(now.temperature_2m ?? 0), wind: to_float(now.wind_speed_10m ?? 0), code: now.weather_code ?? 0,
        hours: map(enumerate(hourly.time), ((index, moment)) => {
            time: moment, temperature: number(hourly.temperature_2m, index), rain_chance: to_int(number(hourly.precipitation_probability, index)),
            rain: number(hourly.precipitation, index), wind: number(hourly.wind_speed_10m, index), code: to_int(number(hourly.weather_code, index)),
        }),
        days: map(enumerate(daily.time), ((index, moment)) => {
            time: moment, high: number(daily.temperature_2m_max, index), low: number(daily.temperature_2m_min, index),
            rain: number(daily.precipitation_sum, index), rain_chance: to_int(number(daily.precipitation_probability_max, index)),
            wind: number(daily.wind_speed_10m_max, index), sunrise: to_int(number(daily.sunrise, index)), sunset: to_int(number(daily.sunset, index)),
            code: to_int(number(daily.weather_code, index)),
        }),
    })
}

/// A temperature as it is said: `16°`.
share fn degrees(temperature: Float) -> String = `${to_int(math.round(temperature))}°`
