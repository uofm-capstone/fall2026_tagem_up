class ClientNotesSprintEvaluatorService
  def initialize(entries, sprint:, as_of: Date.current)
    @entries = entries
    @sprint = sprint
    @as_of = as_of
  end

  def evaluate
    start_date = @sprint&.start_date&.to_date
    end_date = @sprint&.end_date&.to_date

    unless valid_sprint_range?(start_date, end_date)
      return {
        qualified: nil,
        error: :invalid_sprint_date_range
      }
    end

    evaluated_entries = evaluate_entries

    sprint_entries = filter_sprint_entries(
      evaluated_entries,
      start_date,
      end_date
    )

    {
      sprint_id: @sprint.id,
      semester_id: @sprint.semester_id,
      sprint_name: @sprint.name,
      start_date: start_date,
      end_date: end_date,
      as_of: @as_of,
      total_entry_count: @entries.size,
      evaluated_entry_count: evaluated_entries.size,
      excluded_entry_count: @entries.size - evaluated_entries.size,
      sprint_entry_count: sprint_entries.size,
      entry_results: sprint_entries
    }.merge(aggregate_sprint_results(sprint_entries))
  end

  private

  def aggregate_sprint_results(entries)
    qualifying_entries = entries.select do |entry|
      entry[:qualified]
    end

    rejected_entries = entries.reject do |entry|
      entry[:qualified]
    end

    warning_entries = entries.select do |entry|
      entry[:warnings].any?
    end

    {
      qualified: qualifying_entries.any?,
      qualifying_entry_count: qualifying_entries.size,
      rejected_entry_count: rejected_entries.size,
      warning_entry_count: warning_entries.size,
      qualifying_dates: qualifying_entries.map do |entry|
        entry[:date]
      end.uniq.sort
    }
  end

  def filter_sprint_entries(entries, start_date, end_date)
    sprint_range = start_date..end_date

    entries.select do |entry|
      sprint_range.cover?(entry[:date])
    end
  end

  def valid_sprint_range?(start_date, end_date)
    start_date.present? &&
      end_date.present? &&
      start_date <= end_date
  end

  def chronological_entries
    @entries.each_with_index
      .select do |entry, _index|
        entry[:date].instance_of?(Date) &&
          entry[:date] <= @as_of
      end
      .sort_by do |entry, index|
        [
          entry[:date],
          entry[:start_position] || index,
          index
        ]
      end
      .map(&:first)
  end

  def evaluate_entries
    previous_entries = []

    chronological_entries.map do |entry|
      validation = ClientNotesContentValidatorService.new(
        entry,
        previous_entries: previous_entries
      ).validate

      result = {
        date: entry[:date],
        heading: entry[:heading],
        start_position: entry[:start_position],
        end_position: entry[:end_position],
        qualified: validation[:qualified],
        reasons: validation[:reasons],
        warnings: validation[:warnings],
        metrics: validation[:metrics]
      }

      previous_entries << entry

      result
    end
  end
end
