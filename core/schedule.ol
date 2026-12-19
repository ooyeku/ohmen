//! schedule: when each source is fetched next. One clock drives every
//! refresh: each source has a pace, a failure stretches the wait
//! (doubling up to a ceiling), one that could not be reached at all is
//! tried again soon, and a little jitter, the same for a
//! source every time, keeps sources that share a pace from all firing in
//! the same second. Pure: times are passed in.

/// A source's place in the schedule: how often it runs, how many times
/// in a row it failed, and the earliest it may run again (Unix seconds).
share type Slot = { every: Int, failures: Int, next_at: Int }

/// The longest a failing source waits between tries.
share let LONGEST_WAIT_SECONDS = 21600

// A source's jitter is up to this part of its pace.
let JITTER_PART = 10
let LONGEST_DOUBLING = 6

/// A slot that runs every `every` seconds, due at once.
share fn new_slot(every: Int) -> Slot = { every: every, failures: 0, next_at: 0 }

/// The seconds a source waits after a run: its pace, doubled for each
/// failure in a row, at most LONGEST_WAIT_SECONDS, plus its jitter.
share fn wait_after(slot: Slot, name: String) -> Int = {
    let doubling = math.pow(2, min(slot.failures, LONGEST_DOUBLING)) |> to_int
    min(LONGEST_WAIT_SECONDS, slot.every * doubling) + jitter_of(name, slot.every)
}

/// A source's jitter: the same few seconds every time for one name.
share fn jitter_of(name: String, every: Int) -> Int = {
    let spread = max(1, every / JITTER_PART)
    math.abs(str.hash(name)) % spread
}

/// The slot after a run that went well at `now`.
share fn slot_after_success(slot: Slot, name: String, now: Int) -> Slot = {
    let reset = { ...slot, failures: 0 }
    { ...reset, next_at: now + wait_after(reset, name) }
}

/// Why a request failed when it never got there, as ohmen says it.
share let NO_CONNECTION = "no connection"
share let TIMED_OUT = "timed out"

// After those, the first wait before the next try, and the longest.
let FIRST_RETRY_SECONDS = 30
let LONGEST_RETRY_SECONDS = 900

/// Did a request fail before any server answered?
share fn is_unreached(why: String) -> Bool = why == NO_CONNECTION || why == TIMED_OUT

/// The seconds before a source that could not be reached is tried again,
/// after `failures` in a row: 30, 60, 120, up to a quarter of an hour.
share fn retry_wait(failures: Int) -> Int = min(LONGEST_RETRY_SECONDS, FIRST_RETRY_SECONDS * to_int(math.pow(2, clamp(failures - 1, 0, LONGEST_DOUBLING))))

/// The slot after a run that failed at `now` because of `why`.
share fn slot_after_failure(slot: Slot, name: String, now: Int, why: String = "") -> Slot = {
    let failed = { ...slot, failures: slot.failures + 1 }
    { ...failed, next_at: now + (if is_unreached(why) => retry_wait(failed.failures) else => wait_after(failed, name)) }
}

/// The names of the slots due at `now`, in the map's order.
share fn due_names(slots: Map<String, Slot>, now: Int) -> [String] =
    filter(map_keys(slots), (name) => slots[name].next_at <= now)

/// The slot with a new pace, keeping its failures; due no later than
/// one new pace from `now`.
share fn slot_with_pace(slot: Slot, every: Int, now: Int) -> Slot =
    { ...slot, every: every, next_at: min(slot.next_at, now + every) }
