require "test_helper"

class ClientNotesSprintEvaluatorServiceTest < ActiveSupport::TestCase
  SprintData = Struct.new(
    :id, :semester_id, :name, :start_date, :end_date,
    keyword_init: true
  )

  STANDARD_CONTENT = "Discussed deployment requirements with the client and reviewed GitHub permissions. The team agreed to configure Google Cloud before the next progress check."

  DISTINCT_CONTENT = "The client expressed concerns about inaccurate sprint metrics and requested changes to the status page. The team agreed to investigate the calculation errors."

  ATTEMPT_CONTENT = "Attempted to contact the client and reschedule our project meeting."

  setup do
    @sprint = SprintData.new(
      id: 1,
      semester_id: 1,
      name: "Sprint 2",
      start_date: Date.new(2026, 9, 22),
      end_date: Date.new(2026, 10, 8)
    )

    @as_of = Date.new(2026, 12, 10)
  end

  test "qualifies meaningful entry within sprint" do
    result = evaluate([
      entry("2026-09-25", STANDARD_CONTENT)
    ])

    assert_equal true, result[:qualified]
    assert_equal 1, result[:qualifying_entry_count]
    assert_equal 0, result[:rejected_entry_count]
  end

  test "includes both sprint date boundaries" do
    result = evaluate([
      entry("2026-09-22", STANDARD_CONTENT),
      entry("2026-10-08", DISTINCT_CONTENT, 2)
    ])

    assert_equal true, result[:qualified]
    assert_equal 2, result[:qualifying_entry_count]
    assert_equal [
      Date.new(2026, 9, 22),
      Date.new(2026, 10, 8)
    ], result[:qualifying_dates]
  end

  test "excludes entries outside sprint" do
    result = evaluate([
      entry("2026-09-21", STANDARD_CONTENT),
      entry("2026-10-09", DISTINCT_CONTENT, 2)
    ])

    assert_equal false, result[:qualified]
    assert_equal 0, result[:sprint_entry_count]
  end

  test "excludes future entries" do
    result = evaluate(
      [entry("2026-10-01", STANDARD_CONTENT)],
      as_of: Date.new(2026, 9, 30)
    )

    assert_equal false, result[:qualified]
    assert_equal 0, result[:sprint_entry_count]
    assert_equal 1, result[:excluded_entry_count]
  end

  test "excludes entries without valid dates" do
    invalid_entry = entry("2026-09-25", STANDARD_CONTENT)
    invalid_entry[:date] = nil

    result = evaluate([invalid_entry])

    assert_equal false, result[:qualified]
    assert_equal 1, result[:excluded_entry_count]
  end

  test "returns false for empty document" do
    result = evaluate([])

    assert_equal false, result[:qualified]
    assert_equal 0, result[:sprint_entry_count]
    assert_empty result[:qualifying_dates]
  end

  test "rejects empty and superficial content" do
    result = evaluate([
      entry("2026-09-25", ""),
      entry("2026-09-26", "Met with client.", 2)
    ])

    assert_equal false, result[:qualified]
    assert_equal 2, result[:rejected_entry_count]
  end

  test "qualifies documented meeting attempt" do
    result = evaluate([
      entry("2026-09-25", ATTEMPT_CONTENT)
    ])

    assert_equal true, result[:qualified]
    assert_equal 1, result[:qualifying_entry_count]

    assert_equal :meeting_attempt,
      result[:entry_results].first[:metrics][:qualification_path]
  end

  test "qualifies alternative contact methods" do
    contents = [
      "Emailed the client twice about our meeting but received no response.",
      "Called the sponsor regarding our project meeting but received no answer.",
      "Messaged the client twice about arranging our meeting for this week.",
      "Reached out to the client regarding our meeting but received no response.",
      "Sent a meeting invitation to the client but received no response."
    ]

    contents.each do |content|
      result = evaluate([
        entry("2026-09-25", content)
      ])

      assert_equal true, result[:qualified], content
    end
  end

  test "rejects negated and hypothetical meeting attempts" do
    contents = [
      "We never contacted the client about our meeting during this sprint.",
      "We never attempted to reschedule our project meeting with the client.",
      "If we contacted the client tomorrow, our meeting might still happen."
    ]

    contents.each do |content|
      result = evaluate([
        entry("2026-09-25", content)
      ])

      assert_equal false, result[:qualified], content
    end
  end

  test "rejects duplicate content from earlier sprint" do
    result = evaluate([
      entry("2026-09-10", STANDARD_CONTENT),
      entry("2026-09-25", STANDARD_CONTENT, 2)
    ])

    assert_equal false, result[:qualified]
    assert_equal 1, result[:rejected_entry_count]

    assert_includes result[:entry_results].first[:reasons],
      :duplicate_content
  end

  test "evaluates duplicates chronologically" do
    result = evaluate([
      entry("2026-09-28", STANDARD_CONTENT, 2),
      entry("2026-09-25", STANDARD_CONTENT)
    ])

    assert_equal true, result[:qualified]
    assert_equal 1, result[:qualifying_entry_count]
    assert_equal 1, result[:rejected_entry_count]

    assert_equal [Date.new(2026, 9, 25)],
      result[:qualifying_dates]
  end

  test "warns about near duplicate content" do
    near_duplicate = STANDARD_CONTENT.sub(
      "configure", "prepare"
    )

    result = evaluate([
      entry("2026-09-10", STANDARD_CONTENT),
      entry("2026-09-25", near_duplicate, 2)
    ])

    assert_equal true, result[:qualified]
    assert_equal 1, result[:warning_entry_count]

    assert_includes result[:entry_results].first[:warnings],
      :near_duplicate_content
  end

  test "aggregates qualifying and rejected entries" do
    result = evaluate([
      entry("2026-09-22", STANDARD_CONTENT),
      entry("2026-09-24", "Met with client.", 2),
      entry("2026-10-01", DISTINCT_CONTENT, 3)
    ])

    assert_equal true, result[:qualified]
    assert_equal 3, result[:sprint_entry_count]
    assert_equal 2, result[:qualifying_entry_count]
    assert_equal 1, result[:rejected_entry_count]

    assert_equal result[:sprint_entry_count],
      result[:qualifying_entry_count] +
      result[:rejected_entry_count]
  end

  test "returns unique qualifying dates" do
    result = evaluate([
      entry("2026-09-25", STANDARD_CONTENT),
      entry("2026-09-25", DISTINCT_CONTENT, 2)
    ])

    assert_equal 2, result[:qualifying_entry_count]

    assert_equal [Date.new(2026, 9, 25)],
      result[:qualifying_dates]
  end

  test "returns unavailable result for invalid sprint range" do
    @sprint.end_date = Date.new(2026, 9, 1)

    result = evaluate([])

    assert_nil result[:qualified]
    assert_equal :invalid_sprint_date_range, result[:error]
  end

  private

  def entry(date, content, position = 1)
    {
      date: Date.iso8601(date),
      heading: date,
      content: content,
      start_position: position,
      end_position: position
    }
  end

  def evaluate(entries, as_of: @as_of)
    ClientNotesSprintEvaluatorService.new(
      entries,
      sprint: @sprint,
      as_of: as_of
    ).evaluate
  end
end