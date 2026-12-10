namespace :client_notes do
  desc "Analyze a local Word document against a specified sprint"

  task analyze: :environment do
    file_path = ENV["FILE"]
    sprint_id = ENV["SPRINT_ID"]

    abort "FILE is required." if file_path.blank?
    abort "SPRINT_ID is required." if sprint_id.blank?
    abort "Document not found." unless File.file?(file_path)

    sprint = Sprint.find_by(id: sprint_id)
    abort "Sprint not found." unless sprint

    begin
      paragraphs =
        ClientNotesDocumentExtractorService.new(file_path).extract

      entries =
        ClientNotesEntryParserService.new(paragraphs).parse

      result =
        ClientNotesSprintEvaluatorService.new(
          entries,
          sprint: sprint
        ).evaluate

      puts "=" * 60
      puts "CLIENT MEETING NOTES ANALYSIS"
      puts "=" * 60

      puts "Document: #{File.basename(file_path)}"
      puts "Sprint: #{sprint.name}"
      puts "Start date: #{sprint.start_date.to_date}"
      puts "End date: #{sprint.end_date.to_date}"

      puts "-" * 60

      if result[:qualified].nil?
        abort "Analysis unavailable: #{result[:error]}"
      end

      puts "Extracted paragraphs: #{paragraphs.size}"
      puts "Total dated entries: #{entries.size}"
      puts "Sprint entries: #{result[:sprint_entry_count]}"
      puts "Qualifying entries: #{result[:qualifying_entry_count]}"
      puts "Rejected entries: #{result[:rejected_entry_count]}"
      puts "Entries with warnings: #{result[:warning_entry_count]}"
      puts "Excluded entries: #{result[:excluded_entry_count]}"

      puts "-" * 60
      puts "ENTRY RESULTS"

      result[:entry_results].each do |entry|
        status = entry[:qualified] ? "QUALIFIED" : "REJECTED"

        puts "#{entry[:date]} | #{status}"

        if entry[:reasons].any?
          puts "  Reasons: #{entry[:reasons].join(', ')}"
        end

        if entry[:warnings].any?
          puts "  Warnings: #{entry[:warnings].join(', ')}"
        end
      end

      puts "-" * 60

      status = result[:qualified] ?
        "Sprint Notes Updated" :
        "No Sprint Updates"

      puts "FINAL STATUS: #{status}"
      puts "=" * 60

    rescue ClientNotesDocumentExtractorService::ExtractionError => e
      abort "Document extraction failed: #{e.message}"
    end
  end
end