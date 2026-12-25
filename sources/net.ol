//! net: the one door to the network. Every fetcher takes a `get`
//! function, `get(url, headers) -> Result({ status, body, headers })`,
//! so tests hand them one that answers from fixtures and nothing here
//! runs in a test.

use core.schedule { NO_CONNECTION, TIMED_OUT }
use core.version { VERSION }
use fetch { FetchError, NetworkError, Timeout, InvalidUrl, format_fetch_error, get as get_request, live_transport, new_client, send, with_retry }

/// A server's answer: its status, its body as text, and its headers (a
/// map of name to value, or to a list of values).
share type Response = { status: Int, body: String, headers: Any }

/// What ohmen tells servers it is.
share let USER_AGENT = "ohmen/" + VERSION + " (terminal dashboard)"

/// How long one request may take.
share let REQUEST_TIMEOUT_MS = 10000

// A request that found no server, or one too busy to answer, is sent
// once more after a short wait. The schedule has the longer waits.
let RETRY = { max_retries: 1, base_ms: 400, max_ms: 2000 }

/// A `get` that sends its requests through `transport`, with ohmen's user
/// agent, its timeout and one retry; `sleep` waits before that. It asks for
/// gzip, which olang's HTTP client unpacks (since 1.2.1).
share fn getter(transport: Any, sleep: Any = time.sleep) -> (String, Map) -> Result<Response, String> = {
    let client = new_client({ headers: #{ "user-agent": USER_AGENT, "accept-encoding": "gzip" }, timeout_ms: REQUEST_TIMEOUT_MS, transport: transport, sleep: sleep }) |> with_retry(RETRY)
    (url, headers) => match send(client, { ...get_request(url), headers: headers }) {
        Ok(response) => Ok({ status: response.status, body: show(response.body), headers: response.headers }),
        Err(why) => Err(words_of(why)),
    }
}

let send_out = getter(live_transport)

/// A GET over the network; `headers` add to ohmen's own (a feed's
/// validators).
share fn web_get(url: String, headers: Map = #{}) -> Result<Response, String> = send_out(url, headers)

fn words_of(why: FetchError) -> String = match why {
    Timeout(_) => TIMED_OUT,
    NetworkError(said) => plain_reason(said),
    InvalidUrl(said) => plain_reason(said),
    other => format_fetch_error(other),
}

/// Why a request failed, in words for a panel: no connection, timed out,
/// or what the system said without the address.
share fn plain_reason(why: String) -> String = {
    let said = str.to_lower(why)
    if str.contains(said, "timed out") || str.contains(said, "timeout") => TIMED_OUT
    else if any(["connect", "dns error", "unreachable", "network is down"], (sign) => str.contains(said, sign)) => NO_CONNECTION
    else => last(str.split(why, "): ")) ?? why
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
        if sec_contact != "" && str.starts_with(url, SEC_DOCUMENTS) => get(url, map_merge(headers, #{ "user-agent": "ohmen/" + VERSION + " " + sec_contact }))
        else if fred_key != "" && str.starts_with(url, FRED_API) => match get(url + "&api_key=" + fred_key, headers) {
            Err(why) => Err(str.replace(show(why), fred_key, "(key)")),
            answer => answer,
        }
        else => get(url, headers)
}
