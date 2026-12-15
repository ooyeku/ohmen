use core.model { new_model, with_one_more, count_words }

test "the count is said in words" {
    let model = with_one_more(with_one_more(new_model()))
    assert_eq(count_words(model), "The count is 2.")
}
