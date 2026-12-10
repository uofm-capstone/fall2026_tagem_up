
require "test_helper"

class ClientNotesContentValidatorServiceTest < ActiveSupport::TestCase
  STANDARD_CONTENT = (
    "Discussed deployment requirements with the client and reviewed " \
    "GitHub permissions. The team agreed to configure Google Cloud " \
    "before the next progress check."
  ).freeze

  DISTINCT_CONTENT = (
    "The client expressed concerns about inaccurate sprint metrics " \
    "and requested changes to the status page. The team agreed to " \
    "investigate the calculation errors."
  ).freeze

  # --------------------------------------------------
  # Content metrics and normalization
  # --------------------------------------------------

  test "calculates content metrics" do
    result = validate_content("Client client reviewed project.")

    metrics = result[:metrics]

    assert_equal 4, metrics[:word_count]
    assert_equal 3, metrics[:unique_word_count]
    assert_in_delta 0.75, metrics[:unique_word_ratio], 0.0001
  end

  test "normalizes capitalization and whitespace" do
    result = validate_content(" CLIENT \n client \t REVIEWED project ")

    metrics = result[:metrics]

    assert_equal 4, metrics[:word_count]
    assert_equal 3, metrics[:unique_word_count]
  end

  test "normalizes compatible Unicode characters" do
    result = validate_content("Ｃｌｉｅｎｔ client reviewed project")

    metrics = result[:metrics]

    assert_equal 4, metrics[:word_count]
    assert_equal 3, metrics[:unique_word_count]
    assert_includes metrics[:context_signals], :stakeholder
  end

  # --------------------------------------------------
  # Empty and insufficient content
  # --------------------------------------------------

  test "rejects nil content" do
    assert_empty_content(nil)
  end

  test "rejects empty content" do
    assert_empty_content("")
  end

  test "rejects whitespace only content" do
    assert_empty_content("   \n\t   ")
  end

  test "rejects punctuation only content" do
    assert_empty_content("... !!! --- ???")
  end

  test "rejects numbers only content" do
    assert_empty_content("123 456 789 101 202 303")
  end

  test "rejects superficial meeting notes" do
    result = validate_content("Met with client.")

    refute result[:qualified]
    assert_includes result[:reasons], :insufficient_content
    assert_includes result[:reasons], :insufficient_unique_words
    assert_nil result[:metrics][:qualification_path]
  end

  test "rejects repetitive activity keywords" do
    content = "discussed feedback requirements agreed scheduled " * 10

    result = validate_content(content)

    refute result[:qualified]
    assert_equal 50, result[:metrics][:word_count]
    assert_equal 5, result[:metrics][:unique_word_count]

    assert_includes result[:reasons], :insufficient_unique_words
    assert_includes result[:warnings], :low_vocabulary_diversity
  end

  test "rejects technical content without activity signals" do
    content = (
      "The dashboard currently displays incorrect sprint totals " \
      "for several students because the GitHub API returns " \
      "incomplete pagination results for large repositories."
    )

    result = validate_content(content)

    refute result[:qualified]
    assert_includes result[:reasons], :no_meaningful_activity_signals
    assert_empty result[:metrics][:activity_signals]
    assert_includes result[:metrics][:context_signals], :technical
  end

  test "rejects unrelated content despite sufficient length and activity" do
    content = (
      "We discussed dinner plans and reviewed restaurant menus " \
      "before deciding to order pizza with several friends during " \
      "the upcoming weekend."
    )

    result = validate_content(content)

    refute result[:qualified]
    assert_equal :standard, result[:metrics][:qualification_path]
    assert_equal [:no_relevant_context], result[:reasons]
    assert_empty result[:metrics][:context_signals]
  end

  # --------------------------------------------------
  # Standard and concise qualification
  # --------------------------------------------------

  test "qualifies substantial meeting notes through standard path" do
    result = validate_content(STANDARD_CONTENT)

    assert result[:qualified]
    assert_equal :standard, result[:metrics][:qualification_path]
    assert_empty result[:reasons]
    assert_empty result[:warnings]
  end

  test "qualifies concise meaningful client feedback" do
    content = (
      "Client requested changes to the dashboard " \
      "and approved the deployment plan."
    )

    result = validate_content(content)

    assert result[:qualified]
    assert_equal :concise, result[:metrics][:qualification_path]
    assert_empty result[:reasons]
  end

  test "qualifies concise documented meeting attempt" do
    content = (
      "Client unavailable. Team emailed the client " \
      "and requested another meeting."
    )

    result = validate_content(content)

    assert result[:qualified]
    assert_equal 10, result[:metrics][:word_count]
    assert_equal :concise, result[:metrics][:qualification_path]
    assert_includes result[:metrics][:activity_signals],
                    :meeting_coordination
  end

  test "rejects concise content with only one activity category" do
    content = (
      "The client reviewed the application interface " \
      "during the afternoon meeting."
    )

    result = validate_content(content)

    refute result[:qualified]
    assert_nil result[:metrics][:qualification_path]
    assert_equal [:discussion], result[:metrics][:activity_signals]
    assert_includes result[:reasons],
                    :insufficient_qualification_evidence
  end

  test "rejects content below concise minimum word count" do
    content = "Client reviewed dashboard and requested changes today."

    result = validate_content(content)

    refute result[:qualified]
    assert_includes result[:reasons], :insufficient_content
  end

  test "qualifies documented meeting cancellation" do
    content = (
      "The client canceled the scheduled meeting due to an " \
      "unexpected conflict. The team contacted the client and " \
      "requested an alternative meeting time for the following week."
    )

    result = validate_content(content)

    assert result[:qualified]
    assert_includes result[:metrics][:activity_signals],
                    :meeting_coordination
  end

  test "qualifies meeting without requested changes" do
    content = (
      "The team demonstrated the current application to the client. " \
      "The client reviewed the completed features and confirmed " \
      "that no additional changes were necessary."
    )

    result = validate_content(content)

    assert result[:qualified]
    assert_empty result[:reasons]
  end

  test "qualifies meeting with negative project outcome" do
    content = (
      "The client reviewed the application and expressed concerns " \
      "about several unresolved issues. The team was unable to " \
      "complete the requested changes before the meeting."
    )

    result = validate_content(content)

    assert result[:qualified]
    assert_empty result[:reasons]
  end

  # --------------------------------------------------
  # Activity and contextual signals
  # --------------------------------------------------

  test "detects all activity categories" do
    content = (
      "The client reviewed the application and provided feedback. " \
      "The team agreed to implement the requested changes and " \
      "scheduled a follow-up meeting."
    )

    result = validate_content(content)

    expected = [
      :discussion,
      :feedback,
      :decisions_and_actions,
      :meeting_coordination
    ]

    assert_equal expected.sort,
                 result[:metrics][:activity_signals].sort
  end

  test "detects all contextual categories" do
    result = validate_content(STANDARD_CONTENT)

    expected = [:stakeholder, :project, :technical]

    assert_equal expected.sort,
                 result[:metrics][:context_signals].sort
  end

  test "accepts stakeholder context without project or technical context" do
    content = (
      "Client unavailable. Team emailed the client " \
      "and requested another meeting."
    )

    result = validate_content(content)

    assert result[:qualified]
    assert_equal [:stakeholder], result[:metrics][:context_signals]
  end

  # --------------------------------------------------
  # Exact duplicate detection
  # --------------------------------------------------

  test "rejects exact duplicate content" do
    assert_exact_duplicate(STANDARD_CONTENT)
  end

  test "rejects duplicate with different capitalization" do
    assert_exact_duplicate(STANDARD_CONTENT.upcase)
  end

  test "rejects duplicate with different whitespace" do
    assert_exact_duplicate(STANDARD_CONTENT.gsub(" ", "   "))
  end

  test "rejects duplicate with removed sentence punctuation" do
    assert_exact_duplicate(STANDARD_CONTENT.gsub(/[.!?]/, ""))
  end

  test "rejects duplicate with compatible Unicode differences" do
    content = STANDARD_CONTENT.sub("GitHub", "ＧｉｔＨｕｂ")

    assert_exact_duplicate(content)
  end

  test "does not classify empty content as an exact duplicate" do
    result = validate_content(
      "",
      previous_entries: [{ content: "" }]
    )

    refute result[:qualified]
    refute result[:metrics][:duplicate]
    assert_includes result[:reasons], :empty_content
    refute_includes result[:reasons], :duplicate_content
  end

  # --------------------------------------------------
  # Near duplicate detection
  # --------------------------------------------------

  test "warns about single word replacement" do
    content = STANDARD_CONTENT.sub("configure", "prepare")

    assert_near_duplicate(content)
  end

  test "warns about minor additions" do
    content = STANDARD_CONTENT + " Everything went well."

    assert_near_duplicate(content)
  end

  test "warns about reordered sentences" do
    content = STANDARD_CONTENT.split(". ").reverse.join(". ")

    result = validate_content(
      content,
      previous_entries: standard_history
    )

    assert result[:qualified]
    refute result[:metrics][:duplicate]
    assert result[:metrics][:near_duplicate]
    assert_in_delta 1.0, result[:metrics][:maximum_similarity], 0.0001
    assert_includes result[:warnings], :near_duplicate_content
  end

  test "does not warn about technical change below threshold" do
    content = STANDARD_CONTENT.sub("Google Cloud", "Microsoft Azure")

    result = validate_content(
      content,
      previous_entries: standard_history
    )

    assert result[:qualified]
    refute result[:metrics][:duplicate]
    refute result[:metrics][:near_duplicate]
    assert_in_delta 0.81818,
                    result[:metrics][:maximum_similarity],
                    0.0001
    refute_includes result[:warnings], :near_duplicate_content
  end

  test "does not warn about substantial additional information" do
    content = STANDARD_CONTENT + (
      " The client also requested changes to student permissions " \
      "and identified several problems with the dashboard."
    )

    result = validate_content(
      content,
      previous_entries: standard_history
    )

    assert result[:qualified]
    refute result[:metrics][:duplicate]
    refute result[:metrics][:near_duplicate]
    refute_includes result[:warnings], :near_duplicate_content
  end

  test "does not warn about distinct meeting content" do
    result = validate_content(
      DISTINCT_CONTENT,
      previous_entries: standard_history
    )

    assert result[:qualified]
    refute result[:metrics][:duplicate]
    refute result[:metrics][:near_duplicate]
    assert_in_delta 0.18182,
                    result[:metrics][:maximum_similarity],
                    0.0001
  end

  test "warns when similarity equals threshold" do
    words = %w[
      client reviewed application requirements deployment
      database interface repository testing software
      project features prototype system backlog
      sprint feedback agreed scheduled dashboard
    ]

    previous = words.join(" ")
    current = words.first(17).join(" ")

    result = validate_content(
      current,
      previous_entries: [{ content: previous }]
    )

    refute result[:metrics][:duplicate]
    assert result[:metrics][:near_duplicate]
    assert_in_delta 0.85, result[:metrics][:maximum_similarity], 0.0001
    assert_includes result[:warnings], :near_duplicate_content
  end

  test "near duplicate warning does not override content rejection" do
    previous = "client reviewed application project feedback"
    current = "client feedback reviewed application project"

    result = validate_content(
      current,
      previous_entries: [{ content: previous }]
    )

    refute result[:qualified]
    refute result[:metrics][:duplicate]
    assert result[:metrics][:near_duplicate]

    assert_includes result[:reasons], :insufficient_content
    assert_includes result[:warnings], :near_duplicate_content
  end

  # --------------------------------------------------
  # Historical comparisons
  # --------------------------------------------------

  test "detects exact duplicate of older historical entry" do
    history = [
      { content: STANDARD_CONTENT },
      { content: DISTINCT_CONTENT }
    ]

    result = validate_content(
      STANDARD_CONTENT,
      previous_entries: history
    )

    refute result[:qualified]
    assert result[:metrics][:duplicate]
    assert_includes result[:reasons], :duplicate_content
  end

  test "detects near duplicate of older historical entry" do
    history = [
      { content: STANDARD_CONTENT },
      { content: DISTINCT_CONTENT }
    ]

    content = STANDARD_CONTENT.sub("configure", "prepare")

    result = validate_content(
      content,
      previous_entries: history
    )

    assert result[:qualified]
    assert result[:metrics][:near_duplicate]
    assert_in_delta 0.90476,
                    result[:metrics][:maximum_similarity],
                    0.0001
  end

  test "returns zero similarity without previous entries" do
    result = validate_content(STANDARD_CONTENT)

    assert result[:qualified]
    refute result[:metrics][:duplicate]
    refute result[:metrics][:near_duplicate]
    assert_equal 0.0, result[:metrics][:maximum_similarity]
  end

  test "handles empty historical content" do
    history = [
      { content: nil },
      { content: "" },
      { content: "   " }
    ]

    result = validate_content(
      STANDARD_CONTENT,
      previous_entries: history
    )

    assert result[:qualified]
    refute result[:metrics][:duplicate]
    refute result[:metrics][:near_duplicate]
    assert_equal 0.0, result[:metrics][:maximum_similarity]
  end

  # --------------------------------------------------
  # Return structure
  # --------------------------------------------------

  test "returns complete validation result structure" do
    result = validate_content(STANDARD_CONTENT)

    expected_keys = [
      :qualified,
      :reasons,
      :warnings,
      :metrics
    ]

    expected_metrics = [
      :word_count,
      :unique_word_count,
      :unique_word_ratio,
      :activity_signals,
      :context_signals,
      :qualification_path,
      :duplicate,
      :near_duplicate,
      :maximum_similarity
    ]

    assert_equal expected_keys.sort, result.keys.sort
    assert_equal expected_metrics.sort, result[:metrics].keys.sort

    assert_kind_of Array, result[:reasons]
    assert_kind_of Array, result[:warnings]
    assert_kind_of Hash, result[:metrics]
  end

  private

  def validate_content(content, previous_entries: [])
    ClientNotesContentValidatorService.new(
      {
        date: Date.new(2026, 10, 20),
        content: content
      },
      previous_entries: previous_entries
    ).validate
  end

  def standard_history
    [
      {
        date: Date.new(2026, 9, 22),
        content: STANDARD_CONTENT
      }
    ]
  end

  def assert_empty_content(content)
    result = validate_content(content)

    refute result[:qualified]
    assert_equal [:empty_content], result[:reasons]
    assert_equal 0, result[:metrics][:word_count]
    assert_equal 0, result[:metrics][:unique_word_count]
    assert_equal 0.0, result[:metrics][:unique_word_ratio]
    assert_empty result[:metrics][:activity_signals]
    assert_empty result[:metrics][:context_signals]
    assert_nil result[:metrics][:qualification_path]
  end

  def assert_exact_duplicate(content)
    result = validate_content(
      content,
      previous_entries: standard_history
    )

    refute result[:qualified]
    assert result[:metrics][:duplicate]
    refute result[:metrics][:near_duplicate]
    assert_equal 1.0, result[:metrics][:maximum_similarity]
    assert_includes result[:reasons], :duplicate_content
    refute_includes result[:warnings], :near_duplicate_content
  end

  def assert_near_duplicate(content)
    result = validate_content(
      content,
      previous_entries: standard_history
    )

    assert result[:qualified]
    refute result[:metrics][:duplicate]
    assert result[:metrics][:near_duplicate]

    assert_operator result[:metrics][:maximum_similarity],
                    :>=,
                    ClientNotesContentValidatorService::NEAR_DUPLICATE_THRESHOLD

    assert_includes result[:warnings], :near_duplicate_content
    assert_empty result[:reasons]
  end
end
