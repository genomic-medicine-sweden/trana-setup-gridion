#!/bin/bash

source_dir="$1"
output_dir="$2"
remote_basedir="$3"

set -euo pipefail

today=$(date +%y%m%d)
zip_name="16S${today}_full_results.zip"

# Check input
if [[ ! -d "$source_dir/krona" || ! -d "$source_dir/reports" ]]; then
    echo "[!] Missing krona or reports directory in $source_dir"
    exit 1
fi

if [[ -e "$output_dir" ]]; then
    echo "[!] Output directory already exists: $output_dir"
    exit 1
fi

if [[ ! -e "$remote_basedir" ]]; then
    echo "[!] Remote base dir does not exist: $remote_basedir"
    exit 1
fi

mkdir -p "$output_dir"

# Copy the barcodesheet file
csv_file=$(find "$source_dir" -maxdepth 1 -type f -name '16s_ont_*.csv' -print -quit)

if [[ -z "$csv_file" ]]; then
    echo "[!] No 16s_ont_*.csv file found in $source_dir"
    exit 1
fi

cp -a "$csv_file" "$output_dir/"

# Copy the Nanopore report
report_file=$(find "$source_dir" -maxdepth 1 -type f -name 'report_*.html' -print -quit)

if [[ -z "$report_file" ]]; then
    echo "[!] No report_*.html file found in $source_dir"
    exit 1
fi

cp -a "$report_file" "$output_dir/"

# Create output directories
mkdir -p "$output_dir/Krona and reports"
mkdir -p "$output_dir/html"

# Copy Krona and report files without their original subdirectories
cp -a "$source_dir/krona/." "$output_dir/Krona and reports/"
cp -a "$source_dir/reports/." "$output_dir/Krona and reports/"

# Duplicate files into html
cp -a "$output_dir/Krona and reports/." "$output_dir/html/"

# Rename Krona files
shopt -s nullglob

for file in "$output_dir/html/"*_krona.html; do
    filename=$(basename "$file")
    sample=${filename%_krona.html}

    mv "$file" "$output_dir/html/16S_${sample}_1_${today}_1.krona.html"
done

# Rename report files
for file in "$output_dir/html/"*_report.html; do
    filename=$(basename "$file")
    sample=${filename%_report.html}

    mv "$file" "$output_dir/html/16S_${sample}_1_${today}_2.report.html"
done

# Compress only html
echo "[>] Compressing html directory..."

(
    cd "$output_dir"
    zip -r "$zip_name" html
)

# Remove uncompressed html directory
#rm -rf "$output_dir/html"

echo "[x] Finished copying and compressing results."
echo "Output directory: $output_dir"
echo "ZIP file: $output_dir/$zip_name"

echo "[>] Starting copying to U..."
run_id=$(basename ${source_dir//-[0-9]*/})
remote_dir="${remote_basedir}/output/${run_id}_results"
mkdir -p ${remote_dir}
rsync -rtv ${output_dir}/* ${remote_dir}/
echo "[x] Finished copying to U"
