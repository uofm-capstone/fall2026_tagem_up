
require "test_helper"
require "tmpdir"
require "fileutils"
require "zip"

class ClientNotesDocumentExtractorServiceTest < ActiveSupport::TestCase
  setup do
    @temp_dir = Dir.mktmpdir("client_notes_test")
    @file_path = File.join(@temp_dir, "notes.docx")
  end

  teardown do
    FileUtils.remove_entry(@temp_dir) if File.directory?(@temp_dir)
  end

  test "extracts paragraphs in document order" do
    create_docx(<<~XML)
      <w:p><w:r><w:t>Client Meeting Notes</w:t></w:r></w:p>
      <w:p><w:r><w:t>9/22/2026</w:t></w:r></w:p>
      <w:p><w:r><w:t>Discussed deployment.</w:t></w:r></w:p>
    XML

    paragraphs = extract

    assert_equal [
      "Client Meeting Notes",
      "9/22/2026",
      "Discussed deployment."
    ], paragraphs.map { |p| p[:text] }

    assert_equal [1, 2, 3],
                 paragraphs.map { |p| p[:position] }
  end

  test "joins text split across multiple runs" do
    create_docx(<<~XML)
      <w:p>
        <w:r><w:t>Discussed </w:t></w:r>
        <w:r><w:t>deployment</w:t></w:r>
        <w:r><w:t> requirements.</w:t></w:r>
      </w:p>
    XML

    assert_equal "Discussed deployment requirements.",
                 extract.first[:text]
  end

  test "ignores empty paragraphs and preserves positions" do
    create_docx(<<~XML)
      <w:p><w:r><w:t>First paragraph</w:t></w:r></w:p>
      <w:p/>
      <w:p><w:r><w:t>   </w:t></w:r></w:p>
      <w:p><w:r><w:t>Second paragraph</w:t></w:r></w:p>
    XML

    paragraphs = extract

    assert_equal 2, paragraphs.size
    assert_equal [1, 4],
                 paragraphs.map { |p| p[:position] }
  end

  test "preserves paragraph styles" do
    create_docx(<<~XML)
      <w:p>
        <w:pPr>
          <w:pStyle w:val="Heading1"/>
        </w:pPr>
        <w:r><w:t>9/22/2026</w:t></w:r>
      </w:p>
    XML

    assert_equal "Heading1", extract.first[:style]
  end

  test "preserves numbering and nested list levels" do
    create_docx(<<~XML)
      <w:p>
        <w:pPr>
          <w:numPr>
            <w:ilvl w:val="1"/>
            <w:numId w:val="4"/>
          </w:numPr>
        </w:pPr>
        <w:r><w:t>Review deployment configuration.</w:t></w:r>
      </w:p>
    XML

    paragraph = extract.first

    assert_equal "4", paragraph[:numbering_id]
    assert_equal 1, paragraph[:list_level]
  end

  test "preserves tabs and explicit line breaks" do
    create_docx(<<~XML)
      <w:p>
        <w:r>
          <w:t>Topic</w:t>
          <w:tab/>
          <w:t>Deployment</w:t>
          <w:br/>
          <w:t>Action required</w:t>
          <w:cr/>
          <w:t>Follow up</w:t>
        </w:r>
      </w:p>
    XML

    assert_equal "Topic\tDeployment\nAction required\nFollow up",
                 extract.first[:text]
  end

  test "extracts paragraphs inside tables" do
    create_docx(<<~XML)
      <w:p><w:r><w:t>Meeting summary</w:t></w:r></w:p>
      <w:tbl>
        <w:tr>
          <w:tc>
            <w:p><w:r><w:t>Deployment</w:t></w:r></w:p>
          </w:tc>
          <w:tc>
            <w:p><w:r><w:t>Pending review</w:t></w:r></w:p>
          </w:tc>
        </w:tr>
      </w:tbl>
    XML

    assert_equal [
      "Meeting summary",
      "Deployment",
      "Pending review"
    ], extract.map { |p| p[:text] }
  end

  test "preserves standalone dates and dates within sentences" do
    create_docx(<<~XML)
      <w:p><w:r><w:t>9/22/2026</w:t></w:r></w:p>
      <w:p><w:r><w:t>Next meeting on 10/1/2026.</w:t></w:r></w:p>
      <w:p><w:r><w:t>10/1/2026</w:t></w:r></w:p>
    XML

    assert_equal [
      "9/22/2026",
      "Next meeting on 10/1/2026.",
      "10/1/2026"
    ], extract.map { |p| p[:text] }
  end

  test "returns an empty array for an empty document" do
    create_docx("<w:p/>")

    assert_empty extract
  end

  test "rejects a missing document" do
    error = assert_raises(extraction_error) do
      extract
    end

    assert_match "does not exist", error.message
  end

  test "rejects unsupported document formats" do
    path = File.join(@temp_dir, "notes.txt")
    File.write(path, "Meeting notes")

    error = assert_raises(extraction_error) do
      ClientNotesDocumentExtractorService.new(path).extract
    end

    assert_match "Unsupported document format", error.message
  end

  test "rejects an invalid DOCX archive" do
    File.write(@file_path, "Not a ZIP archive")

    error = assert_raises(extraction_error) do
      extract
    end

    assert_match "Invalid or malformed DOCX", error.message
  end

  test "rejects a document without main XML" do
    Zip::File.open(@file_path, create: true) do |zip|
      zip.get_output_stream("placeholder.txt") do |stream|
        stream.write("Placeholder")
      end
    end

    error = assert_raises(extraction_error) do
      extract
    end

    assert_match "Document XML is missing", error.message
  end

  test "rejects malformed document XML" do
    write_archive("<invalid><unclosed>")

    error = assert_raises(extraction_error) do
      extract
    end

    assert_match "Invalid or malformed DOCX", error.message
  end

  test "rejects XML without a document body" do
    write_archive(<<~XML)
      <w:document
        xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
      </w:document>
    XML

    error = assert_raises(extraction_error) do
      extract
    end

    assert_match "Document body is missing", error.message
  end

  test "rejects documents exceeding the file size limit" do
    File.open(@file_path, "wb") do |file|
      file.truncate(
        ClientNotesDocumentExtractorService::MAX_FILE_SIZE + 1
      )
    end

    error = assert_raises(extraction_error) do
      extract
    end

    assert_match "Document exceeds the file size limit", error.message
  end

  test "rejects decompressed XML exceeding the size limit" do
    oversized_text = "a" * (
      ClientNotesDocumentExtractorService::MAX_XML_SIZE + 1
    )

    create_docx(
      "<w:p><w:r><w:t>#{oversized_text}</w:t></w:r></w:p>"
    )

    error = assert_raises(extraction_error) do
      extract
    end

    assert_match "Document XML exceeds the size limit", error.message
  end

  private

  def extract
    ClientNotesDocumentExtractorService.new(@file_path).extract
  end

  def extraction_error
    ClientNotesDocumentExtractorService::ExtractionError
  end

  def create_docx(body)
    xml = <<~XML
      <?xml version="1.0" encoding="UTF-8"?>
      <w:document
        xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
        <w:body>
          #{body}
        </w:body>
      </w:document>
    XML

    write_archive(xml)
  end

  def write_archive(xml)
    Zip::File.open(@file_path, create: true) do |zip|
      zip.get_output_stream("word/document.xml") do |stream|
        stream.write(xml)
      end
    end
  end
end
