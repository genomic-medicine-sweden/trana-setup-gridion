#!/bin/bash
if [ -z $1 ]; then
    echo "Usage: create-reports.sh <run-outdir> [analysis-type]"
    exit 1
fi
run_outdir=$1
analysis_type=${2:-16s}

# Make execution more robust
# -e          : Exit immediately on error
# -u          : Treat unset variables as an error
# -o pipefail : Changes the return code of a pipeline to the last command with
#               a non-zero exit code
set -euo pipefail


pixi_path=/data/trana/bin/pixi
reporttool_dir=/data/trana/emuse-report
reporttool_path=${reporttool_dir}/make_report.py
report_dir=${run_outdir}/reports
its_config_path=/data/trana/run/its_config.toml

mkdir -p ${report_dir}

has_mapped_reads() {
    # has_mapped_reads() detects if there are unmapped reads in `<filename>`, and
    # exists with a non-zero return code if this is the case.
    infile=${1};
    if [[ -z ${infile} ]]; then
        echo "Usage: has_mapped_reads <infile>";
        return;
    fi;
    awk 'NR > 1 && $1 != "unmapped" && $1 != "mapped_unclassified" { found=1; exit } END { exit !found }' "${infile}"
}

neg_control=""
for sample_path in ${run_outdir}/results/*.fastq_rel-abundance.tsv; do
    if [[ ${sample_path} == *NEG* ]]; then
        neg_control_path=${sample_path};
        neg_control=$(basename ${neg_control_path})
        neg_control=${neg_control%_downsampled.fastq_rel-abundance.tsv}
    fi
done

for sample_path in ${run_outdir}/results/*_downsampled.fastq_rel-abundance.tsv; do
    if [[ ! ( has_mapped_reads "${sample_path}" ) ]]; then
        echo "[!] Skipping report generation for sample ${sample_path}: No mapped reads found";
        continue;
    fi

    echo
    echo "--------------------------------------------------------------------------------"
    echo "SAMPLE PATH: ${sample_path}";
    sample_name=$(basename ${sample_path})
    sample_name=${sample_name%_downsampled.fastq_rel-abundance.tsv}
    echo "SAMPLE NAME: ${sample_name}"
    echo "NEG CONTROL: ${neg_control}"
    report_file=${report_dir}/${sample_name}_report.html
    
    report_args=(
        --input-dir "${run_outdir}"
        --sample-name "${sample_name}"
        --analysis-type "${analysis_type}"
        --alignment-metrics
        --output-file "${report_file}"
    )

    if [[ "${analysis_type}" == "its" ]]; then
        report_args+=(--its-config "${its_config_path}")
    fi

    if [[ -n "${neg_control}" ]]; then
        echo "NEG CONTROL: ${neg_control}"
        report_args+=(--neg-control "${neg_control}")
    else
        echo "No negative control found; generating report without negative control comparison"
    fi

    cd ${reporttool_dir};
    ${pixi_path} run python ${reporttool_path} "${report_args[@]}" \
done
