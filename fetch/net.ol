//! net: the one door to the network. Every fetcher takes a `get`
//! function, `get(url, headers) -> Result({ status, body, headers })`,
//! so tests hand them one that answers from fixtures and nothing here
//! runs in a test.

/// A server's answer: its status, its body as text, and its headers (a
/// map of name to value, or to a list of values).
share type Response = { status: Int, body: String, headers: Any }

/// What ohmen tells servers it is.
share let USER_AGENT = "ohmen/0.1 (terminal dashboard)"

/// How long one request may take.
share let REQUEST_TIMEOUT_MS = 10000

/// A GET over the network, with ohmen's user agent and timeout; `headers`
/// add to them (a feed's validators).
share fn web_get(url: String, headers: Map = #{}) -> Result<Response, String> = {
    let all_headers = map_merge(#{ "user-agent": USER_AGENT }, headers)
    match http.get(url, { headers: all_headers, timeout_ms: REQUEST_TIMEOUT_MS }) {
        Ok(response) => Ok({ status: response.status, body: show(response.body), headers: response.headers }),
        Err(why) => Err(show(why)),
    }
}

/// The body of a response that went well, or `Err` naming the status.
share fn body_of(response: Response) -> Result<String, String> = if response.status >= 200 && response.status < 300 => Ok(response.body) else => Err(`HTTP ${response.status}`)

// The SEC's documents, which it gives only to readers that say who they
// are, and FRED, which wants a key.
let SEC_DOCUMENTS = "https://www.sec.gov/"
let FRED_API = "https://api.stlouisfed.org/"

/// `get` with what two sources ask for, when the settings have it: the
/// contact the SEC wants in the user agent, sent to www.sec.gov and
/// nowhere else, and FRED's key, kept out of any error's words.
share fn with_access(get: (String, Map) -> Result<Response, String>, sec_contact: String, fred_key: String) -> (String, Map) -> Result<Response, String> = {
    if sec_contact == "" && fred_key == "" => return get
    (url, headers) =>
        if sec_contact != "" && str.starts_with(url, SEC_DOCUMENTS) => get(url, map_merge(headers, #{ "user-agent": "ohmen/0.1 " + sec_contact }))
        else if fred_key != "" && str.starts_with(url, FRED_API) => match get(url + "&api_key=" + fred_key, headers) {
            Err(why) => Err(str.replace(show(why), fred_key, "(key)")),
            answer => answer,
        }
        else => get(url, headers)
}
