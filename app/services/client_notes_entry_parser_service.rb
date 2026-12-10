
require "date"

class ClientNotesEntryParserService
  HEADING_PREFIX = /\A(?:client\s+)?meeting(?:\s+notes)?\s*[:\-–—]\s*/i

  DATE_FORMATS = [
    [%r{\A\d{1,2}/\d{1,2}/\d{4}\z}, "%m/%d/%Y"],
    [/\A\d{1,2}-\d{1,2}-\d{4}\z/, "%m-%d-%Y"],
    [/\A\d{4}-\d{2}-\d{2}\z/, "%Y-%m-%d"],
    [/\A[A-Za-z]+\s+\d{1,2},\s+\d{4}\z/, "%B %d, %Y"],
    [/\A[A-Za-z]{3}\s+\d{1,2},\s+\d{4}\z/, "%b %d, %Y"]
  ].freeze

  def initialize(paragraphs)
    @paragraphs = paragraphs
  end


  def parse
    entries = []
    current_entry = nil

    @paragraphs.each do |paragraph|
      date = parse_date_heading(paragraph[:text])

      if date
        entries << finalize_entry(current_entry) if current_entry

        current_entry = {
          date: date,
          heading: paragraph[:text],
          start_position: paragraph[:position],
          end_position: paragraph[:position],
          paragraphs: []
        }

      elsif date_like_heading?(paragraph[:text])
        entries << finalize_entry(current_entry) if current_entry
        current_entry = nil
      elsif current_entry
        current_entry[:paragraphs] << paragraph
        current_entry[:end_position] = paragraph[:position]
      end

    end

    entries << finalize_entry(current_entry) if current_entry

    entries
  end


  private

  def finalize_entry(entry)
    entry.merge(
      content: entry[:paragraphs]
        .map { |paragraph| paragraph[:text] }
        .join("\n")
    )
  end


  def date_like_heading?(text)
    candidate = text.to_s.strip
    candidate = candidate.sub(HEADING_PREFIX, "")

    DATE_FORMATS.any? do |pattern, _format|
      candidate.match?(pattern)
    end
  end


  def parse_date_heading(text)
    candidate = text.to_s.strip
    candidate = candidate.sub(HEADING_PREFIX, "")

    DATE_FORMATS.each do |pattern, format|
      next unless candidate.match?(pattern)

      begin
        return Date.strptime(candidate, format, Date::GREGORIAN)
      rescue Date::Error
        next
      end
    end

    nil
  end
end
