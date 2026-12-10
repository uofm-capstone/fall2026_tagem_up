
require "test_helper"
require "date"

class ClientNotesEntryParserServiceTest < ActiveSupport::TestCase
  test "recognizes supported numeric date formats" do
    headings = [
      "9/22/2026",
      "09/22/2026",
      "9-22-2026",
      "2026-09-22"
    ]

    headings.each do |heading|
      entries = parse([heading, "Meeting discussion."])

      assert_equal 1, entries.size
      assert_equal Date.new(2026, 9, 22), entries.first[:date]
    end
  end

  test "recognizes written month date formats" do
    headings = [
      "September 22, 2026",
      "Sep 22, 2026"
    ]

    headings.each do |heading|
      entries = parse([heading, "Meeting discussion."])

      assert_equal 1, entries.size
      assert_equal Date.new(2026, 9, 22), entries.first[:date]
    end
  end

  test "recognizes prefixed meeting date headings" do
    headings = [
      "Meeting: 9/22/2026",
      "Meeting Notes - 9/22/2026",
      "Client Meeting Notes: 9/22/2026",
      "Meeting Notes – 9/22/2026",
      "Meeting Notes — 9/22/2026"
    ]

    headings.each do |heading|
      entries = parse([heading])

      assert_equal 1, entries.size
      assert_equal Date.new(2026, 9, 22), entries.first[:date]
      assert_equal heading, entries.first[:heading]
    end
  end

  test "handles surrounding whitespace" do
    entries = parse(["  9/22/2026  "])

    assert_equal 1, entries.size
    assert_equal Date.new(2026, 9, 22), entries.first[:date]
  end

  test "recognizes valid leap year dates" do
    entries = parse(["2/29/2024"])

    assert_equal 1, entries.size
    assert_equal Date.new(2024, 2, 29), entries.first[:date]
  end

  test "rejects invalid calendar dates" do
    headings = [
      "2/29/2026",
      "2/30/2026",
      "13/22/2026",
      "4/31/2026",
      "2026-02-30"
    ]

    headings.each do |heading|
      assert_empty parse([heading])
    end
  end

  test "rejects incomplete dates" do
    headings = [
      "9/22/26",
      "September 22",
      "9/22",
      "September 2026"
    ]

    headings.each do |heading|
      assert_empty parse([heading])
    end
  end

  test "does not recognize embedded dates as headings" do
    assert_empty parse([
      "Our next meeting is on 9/22/2026.",
      "Deployment is scheduled for 10/1/2026."
    ])
  end

  test "groups content under corresponding meeting dates" do
    entries = parse([
      "9/22/2026",
      "Discussed deployment requirements.",
      "Configure Google Cloud.",
      "10/1/2026",
      "Reviewed student permissions."
    ])

    assert_equal 2, entries.size

    assert_equal [
      "Discussed deployment requirements.",
      "Configure Google Cloud."
    ], entries.first[:paragraphs].map { |p| p[:text] }

    assert_equal [
      "Reviewed student permissions."
    ], entries.last[:paragraphs].map { |p| p[:text] }
  end

  test "ignores document preamble before first meeting date" do
    entries = parse([
      "Client Meeting Notes",
      "Team information",
      "9/22/2026",
      "Discussed deployment."
    ])

    assert_equal 1, entries.size
    assert_equal 3, entries.first[:start_position]
    assert_equal "Discussed deployment.", entries.first[:content]
  end

  test "preserves original paragraph positions" do
    paragraphs = [
      { position: 2, text: "9/22/2026" },
      { position: 5, text: "Discussed deployment." },
      { position: 8, text: "Reviewed permissions." },
      { position: 12, text: "10/1/2026" },
      { position: 15, text: "Discussed next steps." }
    ]

    entries = ClientNotesEntryParserService.new(paragraphs).parse

    assert_equal 2, entries.first[:start_position]
    assert_equal 8, entries.first[:end_position]
    assert_equal 12, entries.last[:start_position]
    assert_equal 15, entries.last[:end_position]
  end

  test "preserves paragraph metadata" do
    paragraph = {
      position: 2,
      text: "Configure deployment.",
      style: "Normal",
      numbering_id: "4",
      list_level: 1
    }

    entries = ClientNotesEntryParserService.new([
      { position: 1, text: "9/22/2026" },
      paragraph
    ]).parse

    assert_equal paragraph, entries.first[:paragraphs].first
  end

  test "combines meeting content using newline separators" do
    entries = parse([
      "9/22/2026",
      "Discussed deployment.",
      "Reviewed permissions."
    ])

    assert_equal(
      "Discussed deployment.\nReviewed permissions.",
      entries.first[:content]
    )
  end

  test "retains embedded dates within meeting content" do
    entries = parse([
      "9/22/2026",
      "Next meeting scheduled for 10/1/2026."
    ])

    assert_equal 1, entries.size
    assert_equal(
      "Next meeting scheduled for 10/1/2026.",
      entries.first[:content]
    )
  end

  test "preserves consecutive date headings as empty entries" do
    entries = parse([
      "9/22/2026",
      "10/1/2026",
      "Discussed deployment."
    ])

    assert_equal 2, entries.size
    assert_empty entries.first[:paragraphs]
    assert_equal "", entries.first[:content]
    assert_equal 1, entries.first[:end_position]
  end

  test "preserves an empty final meeting entry" do
    entries = parse([
      "9/22/2026",
      "Discussed deployment.",
      "10/1/2026"
    ])

    assert_equal 2, entries.size
    assert_empty entries.last[:paragraphs]
    assert_equal "", entries.last[:content]
    assert_equal 3, entries.last[:start_position]
    assert_equal 3, entries.last[:end_position]
  end

  test "returns no entries for an empty document" do
    assert_empty parse([])
  end

  test "returns no entries for a document without dates" do
    assert_empty parse([
      "Client Meeting Notes",
      "Discussed deployment requirements."
    ])
  end

  test "preserves repeated meeting dates as separate entries" do
    entries = parse([
      "9/22/2026",
      "Morning meeting.",
      "9/22/2026",
      "Afternoon meeting."
    ])

    assert_equal 2, entries.size
    assert_equal entries.first[:date], entries.last[:date]
    assert_equal "Morning meeting.", entries.first[:content]
    assert_equal "Afternoon meeting.", entries.last[:content]
  end

  test "preserves document order rather than sorting by date" do
    entries = parse([
      "10/1/2026",
      "October meeting.",
      "9/22/2026",
      "September meeting."
    ])

    assert_equal [
      Date.new(2026, 10, 1),
      Date.new(2026, 9, 22)
    ], entries.map { |entry| entry[:date] }
  end


  test "does not attribute invalid dated content to previous meeting" do
    entries = parse([
      "9/22/2026",
      "Discussed deployment.",
      "2/30/2026",
      "Reviewed permissions."
    ])

    assert_equal 1, entries.size
    assert_equal "Discussed deployment.", entries.first[:content]
    assert_equal 2, entries.first[:end_position]
  end

  test "resumes grouping after an invalid date heading" do
    entries = parse([
      "9/22/2026",
      "Discussed deployment.",
      "2/30/2026",
      "Unassigned meeting content.",
      "10/1/2026",
      "Reviewed permissions."
    ])

    assert_equal 2, entries.size
    assert_equal "Discussed deployment.", entries.first[:content]
    assert_equal "Reviewed permissions.", entries.last[:content]
    assert_equal 5, entries.last[:start_position]
  end

  test "recognizes prefixed invalid date headings as boundaries" do
    entries = parse([
      "9/22/2026",
      "Discussed deployment.",
      "Meeting Notes: 2/30/2026",
      "Unassigned content."
    ])

    assert_equal 1, entries.size
    assert_equal "Discussed deployment.", entries.first[:content]
  end

  test "retains embedded invalid dates within ordinary content" do
    entries = parse([
      "9/22/2026",
      "The incorrectly scheduled date was 2/30/2026."
    ])

    assert_equal 1, entries.size
    assert_equal(
      "The incorrectly scheduled date was 2/30/2026.",
      entries.first[:content]
    )
  end


  test "produces consistent results when parsed repeatedly" do
    parser = ClientNotesEntryParserService.new([
      { position: 1, text: "9/22/2026" },
      { position: 2, text: "Discussed deployment." }
    ])

    assert_equal parser.parse, parser.parse
  end

  private

  def parse(texts)
    paragraphs = texts.each_with_index.map do |text, index|
      {
        position: index + 1,
        text: text,
        style: nil,
        numbering_id: nil,
        list_level: nil
      }
    end

    ClientNotesEntryParserService.new(paragraphs).parse
  end
end
