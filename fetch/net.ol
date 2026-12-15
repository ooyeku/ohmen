//! net: the one door to the network. Every fetcher takes a `get`
//! function, `get(url, headers) -> Result({ status, body, headers })`,
//! so tests hand them one that answers from fixtures and nothing here
//! runs in a test.

/// What ohmen tells servers it is.
share let USER_AGENT = "ohmen/0.1 (terminal dashboard)"

/// How long one request may take.
share let REQUEST_TIMEOUT_MS = 10000

/// A GET over the network, with ohmen's user agent and timeout; `headers`
/// add to them (a feed's validators).
share fn web_get(url: String, headers = #{}) = {
    let all_headers = map_merge(#{ "user-agent": USER_AGENT }, headers)
    match http.get(url, { headers: all_headers, timeout_ms: REQUEST_TIMEOUT_MS }) {
        Ok(response) => Ok({ status: response.status, body: show(response.body), headers: response.headers }),
        Err(why) => Err(show(why)),
    }
}

/// The body of a response that went well, or `Err` naming the status.
share fn body_of(response) = if response.status >= 200 && response.status < 300 => Ok(response.body) else => Err(`HTTP ${response.status}`)
