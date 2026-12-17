CV_TEX := assets/files/RJerousekCV_4_21_2026.tex
CV_PDF := assets/files/RJerousekCV_4_21_2026.pdf
ORCID_SYNC := scripts/sync_orcid_publications.rb

.PHONY: cv cv-sync cv_sync
cv:
	@build_dir=$$(mktemp -d); \
	trap 'rm -rf "$$build_dir"' EXIT; \
	xelatex -interaction=nonstopmode -halt-on-error -output-directory="$$build_dir" "$(CV_TEX)" && \
	xelatex -interaction=nonstopmode -halt-on-error -output-directory="$$build_dir" "$(CV_TEX)" && \
	cp "$$build_dir/RJerousekCV_4_21_2026.pdf" "$(CV_PDF)"

cv-sync:
	ruby "$(ORCID_SYNC)"
	$(MAKE) cv

cv_sync: cv-sync
