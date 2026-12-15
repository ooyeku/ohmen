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
