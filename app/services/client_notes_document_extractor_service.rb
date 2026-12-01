
require "zip"
require "nokogiri"

class ClientNotesDocumentExtractorService
  class ExtractionError < StandardError; end

  WORD_NAMESPACE = {
    "w" => "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
  }.freeze

  DOCUMENT_ENTRY = "word/document.xml".freeze

  MAX_FILE_SIZE = 10 * 1024 * 1024
  MAX_XML_SIZE = 20 * 1024 * 1024

  def initialize(file_path)
    @file_path = file_path
  end

  def extract
    validate_file!

    xml = read_document_xml
    document = Nokogiri::XML(xml) do |config|
      config.strict.nonet
    end

    body = document.at_xpath("/w:document/w:body", WORD_NAMESPACE)

    unless body
      raise ExtractionError, "Document body is missing."
    end

    extract_paragraphs(body)
  rescue Zip::Error, Nokogiri::XML::SyntaxError
    raise ExtractionError, "Invalid or malformed DOCX document."
  rescue SystemCallError, IOError
    raise ExtractionError, "Unable to read document."
  end

  private

  def validate_file!
    unless File.file?(@file_path)
      raise ExtractionError, "Document file does not exist."
    end

    unless File.extname(@file_path).downcase == ".docx"
      raise ExtractionError, "Unsupported document format."
    end

    if File.size(@file_path) > MAX_FILE_SIZE
      raise ExtractionError, "Document exceeds the file size limit."
    end
  end

  def read_document_xml
    Zip::File.open(@file_path) do |zip|
      entry = zip.find_entry(DOCUMENT_ENTRY)

      unless entry
        raise ExtractionError, "Document XML is missing."
      end

      if entry.size > MAX_XML_SIZE
        raise ExtractionError, "Document XML exceeds the size limit."
      end

      xml = entry.get_input_stream do |stream|
        stream.read(MAX_XML_SIZE + 1)
      end

      if xml.bytesize > MAX_XML_SIZE
        raise ExtractionError, "Document XML exceeds the size limit."
      end

      xml
    end
  end

  def extract_paragraphs(body)
    body.xpath(".//w:p", WORD_NAMESPACE)
        .each_with_index
        .filter_map do |paragraph, index|

      text = extract_text(paragraph).strip

      next if text.empty?

      {
        position: index + 1,
        text: text,
        style: paragraph_attribute(
          paragraph, "./w:pPr/w:pStyle/@w:val"
        ),
        numbering_id: paragraph_attribute(
          paragraph, "./w:pPr/w:numPr/w:numId/@w:val"
        ),
        list_level: paragraph_attribute(
          paragraph, "./w:pPr/w:numPr/w:ilvl/@w:val"
        )&.to_i
      }
    end
  end

  def extract_text(paragraph)
    paragraph.xpath(
      ".//w:t | .//w:tab | .//w:br | .//w:cr",
      WORD_NAMESPACE
    ).map do |node|
      case node.name
      when "tab"
        "\t"
      when "br", "cr"
        "\n"
      else
        node.text
      end
    end.join
  end

  def paragraph_attribute(paragraph, xpath)
    paragraph.at_xpath(xpath, WORD_NAMESPACE)&.value
  end
end
