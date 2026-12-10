require "digest"
class ClientNotesContentValidatorService
  MIN_WORD_COUNT = 20
  MIN_UNIQUE_WORD_COUNT = 12
  LOW_UNIQUE_WORD_RATIO = 0.35
  NEAR_DUPLICATE_THRESHOLD = 0.85
  MIN_CONCISE_WORD_COUNT = 10
  MIN_CONCISE_UNIQUE_WORD_COUNT = 8
  MIN_CONCISE_ACTIVITY_SIGNALS = 2
  ACTIVITY_PATTERNS = {
    discussion: /\b(?:discuss\w*|review\w*|explain\w*|clarif\w*|evaluat\w*|demonstrat\w*|present\w*)\b/i,

    feedback: /\b(?:feedback|recommend\w*|suggest\w*|request\w*|concern\w*|requirement\w*|priorit\w*)\b/i,

    decisions_and_actions: /\b(?:decid\w*|decision\w*|agre\w*|implement\w*|updat\w*|fix\w*|configur\w*|assign\w*|chang\w*|complet\w*|need\w*|action items?|next steps?)\b/i,

    meeting_coordination: /\b(?:schedul\w*|reschedul\w*|contact\w*|attempt\w*|availab\w*|unavailab\w*|follow[\s-]?up|next meeting|reach out)\b/i
  }.freeze
  CONTEXT_PATTERNS = {
    stakeholder: /\b(?:clients?|sponsors?|customers?|stakeholders?)\b/i,

    project: /\b(?:projects?|applications?|systems?|features?|prototypes?|requirements?|deliverables?|software|development|backlog|sprints?)\b/i,

    technical: /\b(?:deploy\w*|databases?|apis?|interfaces?|repositor(?:y|ies)|test\w*|implement\w*|design\w*|bugs?|errors?|functionality|dashboards?)\b/i
  }.freeze
  MEETING_ATTEMPT_PATTERNS = [
    /\b(?:attempted|tried)\s+to\s+(?:contact|reach(?:\s+out)?|meet|schedule|reschedule)\b/i,
    /\b(?:contacted|emailed|called|messaged|reached\s+out\s+to)\b/i,
    /\b(?:sent|submitted)\s+(?:an?\s+)?(?:email|message|meeting\s+request|meeting\s+invitation|invitation)\b/i
  ].freeze
  MEETING_ATTEMPT_EXCLUSION_PATTERNS = [
    /\b(?:never|not|didn't|did\s+not|haven't|have\s+not|hadn't|had\s+not)\s+(?:attempt(?:ed)?|try|tried|contact(?:ed)?|email(?:ed)?|call(?:ed)?|message(?:d)?|reach(?:ed)?|send|sent|schedul(?:e|ed)|reschedul(?:e|ed))\b/i,
    /\bif\s+(?:we|i|they|the\s+team)\s+(?:contact(?:ed)?|email(?:ed)?|call(?:ed)?|message(?:d)?|reach(?:ed)?|attempt(?:ed)?|try|tried|send|sent|schedul(?:e|ed)|reschedul(?:e|ed))\b/i
  ].freeze




  def initialize(entry, previous_entries: [])
    @entry = entry
    @previous_entries = previous_entries
  end


  def content_metrics
    tokens = tokenize(@entry[:content])
    unique_tokens = tokens.uniq

    {
      word_count: tokens.size,
      unique_word_count: unique_tokens.size,
      unique_word_ratio: tokens.empty? ? 0.0 :
        unique_tokens.size.to_f / tokens.size
    }
  end


  def validate
    metrics = content_metrics

    activity_signals = detect_activity_signals(@entry[:content])
    context_signals = detect_context_signals(@entry[:content])

    duplicate = exact_duplicate?
    similarity = maximum_similarity

    near_duplicate = !duplicate &&
      similarity >= NEAR_DUPLICATE_THRESHOLD

    reasons = []
    warnings = []
    qualification_path = nil

    if metrics[:word_count].zero?
      reasons << :empty_content
    else
      if standard_entry?(metrics, activity_signals)
        qualification_path = :standard
      elsif concise_entry?(metrics, activity_signals)
        qualification_path = :concise
      elsif meeting_attempt_entry?(metrics, context_signals)
        qualification_path = :meeting_attempt

        unless activity_signals.include?(:meeting_coordination)
          activity_signals << :meeting_coordination
        end
      else
        if metrics[:word_count] < MIN_CONCISE_WORD_COUNT
          reasons << :insufficient_content
        end

        if metrics[:unique_word_count] < MIN_CONCISE_UNIQUE_WORD_COUNT
          reasons << :insufficient_unique_words
        end

        if activity_signals.empty?
          reasons << :no_meaningful_activity_signals
        end

        reasons << :insufficient_qualification_evidence if reasons.empty?
      end

      if context_signals.empty?
        reasons << :no_relevant_context
      end

      if metrics[:unique_word_ratio] < LOW_UNIQUE_WORD_RATIO
        warnings << :low_vocabulary_diversity
      end
    end

    reasons << :duplicate_content if duplicate
    warnings << :near_duplicate_content if near_duplicate

    {
      qualified: reasons.empty?,
      reasons: reasons,
      warnings: warnings,
      metrics: metrics.merge(
        activity_signals: activity_signals,
        context_signals: context_signals,
        qualification_path: qualification_path,
        duplicate: duplicate,
        near_duplicate: near_duplicate,
        maximum_similarity: similarity
      )
    }
  end


  private

  def detect_context_signals(content)
    normalized = normalize_content(content)

    CONTEXT_PATTERNS.filter_map do |category, pattern|
      category if normalized.match?(pattern)
    end
  end

  def standard_entry?(metrics, activity_signals)
    metrics[:word_count] >= MIN_WORD_COUNT &&
      metrics[:unique_word_count] >= MIN_UNIQUE_WORD_COUNT &&
      activity_signals.any?
  end

  def concise_entry?(metrics, activity_signals)
    metrics[:word_count] >= MIN_CONCISE_WORD_COUNT &&
      metrics[:unique_word_count] >= MIN_CONCISE_UNIQUE_WORD_COUNT &&
      activity_signals.size >= MIN_CONCISE_ACTIVITY_SIGNALS
  end

  def meeting_attempt_entry?(metrics, context_signals)
    return false if metrics[:word_count] <
      MIN_CONCISE_WORD_COUNT

    return false if metrics[:unique_word_count] <
      MIN_CONCISE_UNIQUE_WORD_COUNT

    return false unless context_signals.include?(:stakeholder)

    normalized = normalize_content(@entry[:content])

    return false unless normalized.match?(
      /\b(?:meet\w*|schedul\w*|reschedul\w*|appointment\w*)\b/i
    )

    return false if MEETING_ATTEMPT_EXCLUSION_PATTERNS.any? do |pattern|
      normalized.match?(pattern)
    end

    MEETING_ATTEMPT_PATTERNS.any? do |pattern|
      normalized.match?(pattern)
    end
  end


  def similarity_tokens(content)
    normalize_content(content)
      .scan(/[\p{L}\p{N}]+/)
      .uniq
  end

  def jaccard_similarity(first_tokens, second_tokens)
    union = first_tokens | second_tokens

    return 0.0 if union.empty?

    (first_tokens & second_tokens).size.to_f / union.size
  end

  def maximum_similarity
    current_tokens = similarity_tokens(@entry[:content])

    return 0.0 if current_tokens.empty?
    return 0.0 if @previous_entries.empty?

    @previous_entries.map do |previous_entry|
      previous_tokens = similarity_tokens(
        previous_entry[:content]
      )

      jaccard_similarity(current_tokens, previous_tokens)
    end.max
  end


  def normalize_content(content)
    content.to_s
      .unicode_normalize(:nfkc)
      .downcase
      .gsub(/[[:space:]]+/, " ")
      .strip
  end


  def detect_activity_signals(content)
    normalized = normalize_content(content)

    ACTIVITY_PATTERNS.filter_map do |category, pattern|
      category if normalized.match?(pattern)
    end
  end


  def tokenize(content)
    normalize_content(content).scan(/\p{L}+\p{N}*/)
  end


  def content_fingerprint(content)
    normalized_tokens = normalize_content(content)
      .scan(/[\p{L}\p{N}]+/)

    return nil if normalized_tokens.empty?

    Digest::SHA256.hexdigest(normalized_tokens.join(" "))
  end

  def exact_duplicate?
    fingerprint = content_fingerprint(@entry[:content])

    return false if fingerprint.nil?

    @previous_entries.any? do |previous_entry|
      content_fingerprint(previous_entry[:content]) == fingerprint
    end
  end

end
