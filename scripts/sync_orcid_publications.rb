#!/usr/bin/env ruby
# Refresh public ORCID works in the marked publication blocks of the CV source.

require "json"
require "net/http"
require "pathname"
require "set"
require "bigdecimal"
require "uri"

ROOT = Pathname.new(__dir__).parent
TEX_PATH = ROOT.join("assets/files/RJerousekCV_4_21_2026.tex")
ORCID_ID = "0000-0002-3671-2005"
API_ROOT = "https://pub.orcid.org/v3.0/#{ORCID_ID}"
HEADERS = {
  "Accept" => "application/vnd.orcid+json",
  "User-Agent" => "rjerousek-cv-orcid-sync/1.0"
}.freeze

def fetch_json(path)
  uri = URI("#{API_ROOT}#{path}")
  response = Net::HTTP.start(uri.host, uri.port, use_ssl: true) do |http|
    http.get(uri.request_uri, HEADERS)
  end
  unless response.is_a?(Net::HTTPSuccess)
    raise "ORCID API returned #{response.code} for #{path}"
  end

  JSON.parse(response.body)
end

def field_value(object, *path)
  path.reduce(object) do |current, key|
    current.is_a?(Hash) ? current[key] : nil
  end
end

def normalized_title(title)
  title.to_s.unicode_normalize(:nfkd).downcase.gsub(/[^\p{Alnum}]/, "")
end

def grant_title_already_listed?(title, known_titles)
  normalized = normalized_title(title)
  known_titles.any? do |known|
    next true if known == normalized

    shorter, longer = [known, normalized].sort_by(&:length)
    shorter.length >= 30 && longer.include?(shorter)
  end
end

def normalized_doi(doi)
  doi.to_s.downcase
     .sub(%r{\Ahttps?://(?:dx\.)?doi\.org/}, "")
     .sub(/\Adoi:\s*/, "")
     .sub(/[.,;]+\z/, "")
     .strip
end

def tex_escape(value)
  replacements = {
    "\\" => "\\textbackslash{}", "&" => "\\&", "%" => "\\%",
    "$" => "\\$", "#" => "\\#", "_" => "\\_", "{" => "\\{",
    "}" => "\\}", "~" => "\\textasciitilde{}", "^" => "\\textasciicircum{}"
  }
  value.to_s.gsub(/[\\&%$#_{}~^]/) { |character| replacements.fetch(character) }
end

def work_type(summary)
  summary["type"] || summary["work-type"] || ""
end

def work_title(work)
  field_value(work, "title", "title", "value") ||
    field_value(work, "title", "value") || "Untitled work"
end

def work_doi(work)
  ids = field_value(work, "external-ids", "external-id") || []
  ids.each do |id|
    return id["external-id-value"] if id["external-id-type"].to_s.downcase == "doi"
  end
  nil
end

def authors_for(work)
  contributors = field_value(work, "contributors", "contributor") || []
  names = contributors.filter_map do |contributor|
    field_value(contributor, "credit-name", "value") ||
      field_value(contributor, "contributor-name", "value")
  end
  return "" if names.empty?

  if names.length > 10
    names = names.first(10) + ["et al."]
  end
  return names.first if names.length == 1

  "#{names[0...-1].join(", ")}, and #{names.last}"
end

def generated_citation(work, summary)
  citation = field_value(work, "citation", "citation-value")
  citation_type = field_value(work, "citation", "citation-type").to_s.upcase
  doi = work_doi(work) || work_doi(summary)

  if citation && !citation.empty? && citation_type != "BIBTEX"
    citation = citation.strip
    citation += " doi:#{doi}" if doi && !normalized_doi(citation).include?(normalized_doi(doi))
    return "\\cvpub{#{tex_escape(citation)}}"
  end

  title = work_title(work)
  year = field_value(work, "publication-date", "year", "value") ||
         field_value(summary, "publication-date", "year", "value") || "n.d."
  venue = field_value(work, "journal-title", "value") ||
          field_value(summary, "journal-title", "value")
  author_text = authors_for(work)
  parts = []
  parts << tex_escape(author_text) unless author_text.empty?
  parts << "(#{tex_escape(year.to_s)})."
  parts << "``#{tex_escape(title)}''."
  parts << "\\textit{#{tex_escape(venue)}}." if venue && !venue.empty?
  parts << "doi:#{tex_escape(doi)}." if doi
  "\\cvpub{#{parts.join(" ")}}"
end

def marker_pattern(section)
  /^% ORCID_SYNC_BEGIN: #{Regexp.escape(section)}\r?\n.*?^% ORCID_SYNC_END: #{Regexp.escape(section)}[ \t]*$/m
end

def existing_manual_titles(source)
  stripped = source.gsub(marker_pattern("refereed"), "")
                   .gsub(marker_pattern("proceedings"), "")
  stripped.scan(/``(.*?)''/).flatten.map { |title| normalized_title(title) }.to_set
end

def existing_grant_titles(source)
  stripped = source.gsub(marker_pattern("grants"), "")
  section = stripped.split("\\cvsection{Research Grants}", 2)[1]
  section = section&.split("\\cvsection{", 2)&.first.to_s
  section.scan(/\\cvitem\{([^{}]*)\}\{/).flatten
          .map { |title| normalized_title(title) }.to_set
end

def existing_service_text(source)
  stripped = source.gsub(marker_pattern("services"), "")
  section = stripped.split("\\cvsection{Service}", 2)[1]
  section = section&.split("\\cvsection{", 2)&.first.to_s
  normalized_title(section)
end

def existing_manual_dois(source)
  stripped = source.gsub(marker_pattern("refereed"), "")
                   .gsub(marker_pattern("proceedings"), "")
  stripped.scan(/(?:doi:\s*|doi\.org\/)(10\.\d{4,9}\/[^\s\]}]+)/i)
          .flatten.map { |doi| normalized_doi(doi) }.to_set
end

def select_summaries
  groups = fetch_json("/works")["group"] || []
  summaries = groups.filter_map do |group|
    versions = group["work-summary"] || []
    versions.max_by { |item| item.fetch("display-index", "0").to_i }
  end
  raise "ORCID returned no public works; leaving the CV unchanged" if summaries.empty?

  summaries
end

def select_funding_summaries
  groups = fetch_json("/fundings")["group"] || []
  groups.filter_map do |group|
    versions = group["funding-summary"] || []
    versions.max_by { |item| item.fetch("display-index", "0").to_i }
  end
end

def select_service_summaries
  groups = fetch_json("/services")["group"] || []
  groups.filter_map do |group|
    versions = group["service-summary"] || []
    versions.max_by { |item| item.fetch("display-index", "0").to_i }
  end
end

def generated_entries(summaries, section, known_titles, known_dois)
  accepted_types = if section == "refereed"
                     %w[journal-article]
                   else
                     %w[conference-paper conference-abstract conference-poster conference-proceedings]
                   end

  entries = summaries.filter_map do |summary|
    next unless accepted_types.include?(work_type(summary))

    title = work_title(summary)
    doi = work_doi(summary)
    next if known_titles.include?(normalized_title(title))
    next if doi && known_dois.include?(normalized_doi(doi))

    put_code = summary["put-code"]
    work = begin
      fetch_json("/work/#{put_code}")
    rescue StandardError => error
      warn "Could not read ORCID work #{put_code}: #{error.message}; using summary data"
      summary
    end
    year = field_value(work, "publication-date", "year", "value") ||
           field_value(summary, "publication-date", "year", "value")
    {
      year: year.to_s.to_i,
      title: title,
      doi: doi,
      tex: generated_citation(work, summary)
    }
  end

  entries.sort_by { |entry| [-entry[:year], entry[:title].downcase] }
         .map { |entry| entry[:tex] }
end

def funding_title(funding)
  field_value(funding, "title", "title", "value") ||
    field_value(funding, "title", "value") || "Untitled grant"
end

def funding_year(funding, date_field)
  field_value(funding, date_field, "year", "value")
end

def format_amount(funding)
  raw_amount = field_value(funding, "amount", "value")
  return nil if raw_amount.nil? || raw_amount.to_s.strip.empty?

  whole_amount = format("%.0f", BigDecimal(raw_amount.to_s))
  grouped_amount = whole_amount.reverse.gsub(/(\d{3})(?=\d)/, "\\1,").reverse
  currency = field_value(funding, "amount", "currency-code")
  currency == "USD" ? "$#{grouped_amount}" : [currency, grouped_amount].compact.join(" ")
rescue ArgumentError
  nil
end

def role_for_funding(funding)
  contributors = field_value(funding, "contributors", "contributor") || []
  own = contributors.find do |contributor|
    field_value(contributor, "contributor-orcid", "path").to_s == ORCID_ID
  end
  own ||= contributors.first if contributors.length == 1
  field_value(own, "contributor-attributes", "contributor-role") if own
end

def grant_date_range(funding, summary)
  start_year = funding_year(funding, "start-date") || funding_year(summary, "start-date")
  end_year = funding_year(funding, "end-date") || funding_year(summary, "end-date")
  return "#{start_year}--#{end_year}" if start_year && end_year
  return "#{start_year}--" if start_year
  return end_year.to_s if end_year

  ""
end

def generated_grants(summaries, known_titles)
  entries = summaries.filter_map do |summary|
    title = funding_title(summary)
    next if grant_title_already_listed?(title, known_titles)

    put_code = summary["put-code"]
    funding = begin
      fetch_json("/funding/#{put_code}")
    rescue StandardError => error
      warn "Could not read ORCID funding item #{put_code}: #{error.message}; using summary data"
      summary
    end
    title = funding_title(funding)
    organization = field_value(funding, "organization", "name") ||
                   field_value(summary, "organization", "name")
    role = role_for_funding(funding)
    amount = format_amount(funding)
    details = []
    details << tex_escape(organization) if organization && !organization.empty?
    details << "Role: #{tex_escape(role)}" if role && !role.empty?
    details << "Amount: #{tex_escape(amount)}" if amount
    year = funding_year(funding, "start-date") || funding_year(summary, "start-date")
    {
      year: year.to_s.to_i,
      title: title,
      tex: "\\cvitem{#{tex_escape(title)}}{#{details.join(" \\\\hfill ")}}{#{tex_escape(grant_date_range(funding, summary))}}"
    }
  end

  entries.sort_by { |entry| [-entry[:year], entry[:title].downcase] }
         .map { |entry| entry[:tex] }
end

def service_title(service)
  field_value(service, "role-title", "value") || "Professional service"
end

def service_date_range(service, summary)
  start_year = funding_year(service, "start-date") || funding_year(summary, "start-date")
  end_year = funding_year(service, "end-date") || funding_year(summary, "end-date")
  return "#{start_year}--#{end_year}" if start_year && end_year
  return "#{start_year}--" if start_year
  return end_year.to_s if end_year

  ""
end

def generated_services(summaries, known_text)
  entries = summaries.filter_map do |summary|
    put_code = summary["put-code"]
    service = begin
      fetch_json("/service/#{put_code}")
    rescue StandardError => error
      warn "Could not read ORCID service item #{put_code}: #{error.message}; using summary data"
      summary
    end
    role = service_title(service)
    organization = field_value(service, "organization", "name") ||
                   field_value(summary, "organization", "name")
    combined = [role, organization].compact.join(" ")
    next if normalized_title(combined).empty? || known_text.include?(normalized_title(combined))
    next if normalized_title(role).length >= 12 && known_text.include?(normalized_title(role))

    details = []
    details << tex_escape(organization) if organization && !organization.empty?
    department = field_value(service, "department-name")
    details << tex_escape(department) if department && !department.empty?
    url = field_value(service, "url", "value")
    details << "\\href{#{tex_escape(url)}}{link}" if url && !url.empty?
    year = funding_year(service, "start-date") || funding_year(summary, "start-date")
    {
      year: year.to_s.to_i,
      role: role,
      tex: "\\cvitem{#{tex_escape(role)}}{#{details.join(" \\\\hfill ")}}{#{tex_escape(service_date_range(service, summary))}}"
    }
  end

  entries.sort_by { |entry| [-entry[:year], entry[:role].downcase] }
         .map { |entry| entry[:tex] }
end

source = TEX_PATH.read(encoding: "UTF-8")
manual_titles = existing_manual_titles(source)
manual_dois = existing_manual_dois(source)
summaries = select_summaries
grant_summaries = select_funding_summaries
service_summaries = select_service_summaries
manual_grant_titles = existing_grant_titles(source)
manual_services = existing_service_text(source)

updated = {
  "refereed" => generated_entries(summaries, "refereed", manual_titles, manual_dois),
  "proceedings" => generated_entries(summaries, "proceedings", manual_titles, manual_dois),
  "grants" => generated_grants(grant_summaries, manual_grant_titles),
  "services" => generated_services(service_summaries, manual_services)
}

updated_source = source.dup
updated.each do |section, entries|
  replacement = [
    "% ORCID_SYNC_BEGIN: #{section}",
    "% Synced from the public ORCID record; edit the record to change these entries.",
    *entries,
    "% ORCID_SYNC_END: #{section}"
  ].join("\n")
  pattern = marker_pattern(section)
  raise "Missing ORCID sync markers for #{section}" unless updated_source.match?(pattern)

  updated_source.sub!(pattern, replacement)
end

if updated_source != source
  TEX_PATH.write(updated_source, encoding: "UTF-8")
  puts "Updated ORCID CV blocks in #{TEX_PATH.relative_path_from(ROOT)}"
else
  puts "ORCID CV blocks are already current"
end
puts "New public ORCID entries added: #{updated.fetch("refereed").length} journal articles, #{updated.fetch("proceedings").length} conference works, #{updated.fetch("grants").length} grants, #{updated.fetch("services").length} professional service activities"
