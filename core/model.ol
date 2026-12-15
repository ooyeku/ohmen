//! ohmen's state and the moves on it: pure values, no I/O, and nothing
//! from the window, so tests need none.

/// The state a session starts with.
share fn new_model() = { count: 0 }

/// `model` with one more counted.
share fn with_one_more(model) = { count: model.count + 1 }

/// The count in words, as the window says it.
share fn count_words(model) -> String = `The count is ${model.count}.`

test "one more counts one" {
    assert_eq(with_one_more(new_model()).count, 1)
}
