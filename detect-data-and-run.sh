#!/bin/bash

deliver_results_script=${TRANA_DELIVER_RESULTS_SCRIPT:-}

# Make execution more robust
# -e          : Exit immediately on error
# -u          : Treat unset variables as an error
# -o pipefail : Changes the return code of a pipeline to the last command with
#               a non-zero exit code
set -euo pipefail

tranadir=/data/trana
barcodesheetdir=${tranadir}/barcodesheets

export NXF_OFFLINE="true"

# Change the below line to 0 to test only the report generation
run_pipeline=1
installdir=${tranadir}/install
nfdir=${tranadir}/trana
rundir=${tranadir}/run
workdir=${tranadir}/work
outdir=${tranadir}/output
max_samplesize=30000
sleep_seconds_before_start=1

pixi_bin=/data/trana/bin/pixi

lock_file=${rundir}/tranarun.lck
if [[ -f ${lock_file} ]]; then
    echo "[!] Found lock file due to on-going TRANA run, so skipping (Lock file: ${lock_file} )";
    exit 1;
fi
# Make sure lock file is cleaned up after us
# IMPORTANT: This should only be done if we are ourselves creating it
cleanup() {
    if [[ -f ${lock_file} ]]; then
        echo "[>] Removing lock file ${lock_file}"
        rm ${lock_file};
        echo "[x] Done removing lock file ${lock_file}"
        echo
    else
        echo "(No lockfile to remove)"
    fi
}
trap cleanup EXIT

# Ensure the logs directory exists
mkdir -p logs

# Run the main loop
for runname_prefix in "16s_ont_" "its_ont_"; do
    if [[ ${runname_prefix} == "16s_ont_" ]]; then
        analysis_type="16s"
    elif [[ ${runname_prefix} == "its_ont_" ]]; then
        analysis_type="its"
    fi

    for samplesheet_path in /data/${runname_prefix}*/*/*/final_summary_*.txt; do
        data_dir=$(dirname ${samplesheet_path});
        fastq_pass_dir=${data_dir}/fastq_pass
        run_id=$(echo ${samplesheet_path} | cut -d '/' -f 3);
        flowcell_id=$(echo ${samplesheet_path} | cut -d '/' -f 5);
        samplesheet_file=$(basename ${samplesheet_path});

        echo "================================================================================";
        echo "${run_id} / ${flowcell_id} / ${samplesheet_file}";
        echo "--------------------------------------------------------------------------------";
        echo

        done_file=${data_dir}/tranarun.done;
        if [[ -f ${done_file} ]]; then
            echo "[x] This run is already finished by TRANA, so skipping: ${run_id} (Done file: ${done_file} )"
        else
            echo "Sleeping for ${sleep_seconds_before_start} seconds to allow any last files to get created ..."
            sleep ${sleep_seconds_before_start}
            echo

            fastq_pass_dir=${data_dir}/fastq_pass
            if [[ ! -d ${fastq_pass_dir} ]]; then
                echo "[!] No fastq_pass folder in ${data_dir} so not starting TRANA!"
            else
                barcodesheet=${barcodesheetdir}/${run_id}.csv;
                echo "[?] Trana not run on this pipeline, so looking for barcodesheet ...";
                echo
                if [[ ! -f ${barcodesheet} ]]; then
                    echo "[!] Did not find corresponding barcodesheet ${barcodesheet} so skipping ..."
                    echo
                else
                    echo "[>] Found corresponding barcodesheet ${barcodesheet}, so starting analysis ..."
                    echo
                    echo "Creating lock file ${lock_file} ..."
                    echo
                    echo "$(date +%Y%m%d-%H%M%S) Trana run starting for ${data_dir}" > ${lock_file}
                    echo
                    start_timestamp=$(date +%Y%m%d-%H%M%S);
                    run_outdir=${outdir}/${run_id}-${start_timestamp};
                    done_file_local=${run_outdir}/tranarun.done;
                    logfile=${run_outdir}/trana-run-${run_id}-${start_timestamp}.log;

                    if [[ $run_pipeline == 1 ]]; then
                        echo "[>] $(date '+%Y-%m-%d %H:%M:%S'): Starting analysis of ${run_id} with ${max_samplesize} reads"

                        if [[ "$analysis_type" == "16s" ]]; then
                            echo "[>] Running 16S analysis ..."

                            cd ${nfdir} && \
                            ${pixi_bin} run --as-is nextflow  \
                                -c ${installdir}/gridion.config \
                                -log ${logfile} \
                                run main.nf \
                                -profile singularity,gridion \
                                --db ${nfdir}/assets/databases/emu_database \
                                --seqtype "lr:hq" \
                                --quality_filtering \
                                --longread_qc_qualityfilter_minlength 1200 \
                                --longread_qc_qualityfilter_maxlength 1800 \
                                --downsample_n_reads ${max_samplesize} \
                                --krona_taxonomy_tab ${nfdir}/assets/databases/krona/taxonomy/taxonomy.tab \
                                --merge_fastq_pass ${fastq_pass_dir} \
                                --barcodes_samplesheet ${barcodesheet} \
                                --keep_files \
                                --outdir ${run_outdir} \
                                -w ${workdir}

                        elif [[ "$analysis_type" == "its" ]]; then
                            echo "[>] Running ITS analysis ..."

                            cd "${nfdir}" && \
                            ${pixi_bin} run --as-is nextflow \
                                -c ${installdir}/gridion.config \
                                -log ${logfile} \
                                run main.nf \
                                -profile singularity,gridion,its \
                                --db ${nfdir}/assets/databases/unite_edited_260625 \
                                --seqtype lr:hq \
                                --downsample_n_reads ${max_samplesize} \
                                --merge_fastq_pass ${fastq_pass_dir} \
                                --barcodes_samplesheet ${barcodesheet} \
                                --keep_files \
                                --outdir ${run_outdir} \
                                -w ${workdir}
                        fi

                        echo "TRANA run completed at $(date +%Y%m%d-%H%M%S)" | tee ${done_file} > ${done_file_local}
                        echo "[x] $(date '+%Y-%m-%d %H:%M:%S'): Finished analysis for ${run_id} with ${max_samplesize} reads"
                        echo "[>] Copying Nanopore run report into run outfolder ..."
                        cp ${data_dir}/report*.html ${run_outdir}/;
                        echo "[x] Done copying Nanopore run report into run outfolder ..."
                        echo "[>] Copying barcodesheet into run outfolder"
                        cp ${barcodesheet} ${run_outdir}/;
                        echo "[x] Done copying barcodesheet into run outfolder"
                    else
                        echo "Skipped running pipeline, since run_pipeline is set to false"
                    fi;
                    echo
                    echo "[>] $(date '+%Y-%m-%d %H:%M:%S'): Starting producing Emuse report for ${run_id} with ${max_samplesize} reads"

                    cd ${rundir};
                    ./create-reports.sh ${run_outdir} ${analysis_type};
                    echo "[x] $(date '+%Y-%m-%d %H:%M:%S'): Finishing producing Emuse report for ${run_id} with ${max_samplesize} reads"
                    echo "[>] Starting copying and compressing of 16S results..."
                    today=$(date +%y%m%d)
                    ./copy-data-to-folder.sh \
                        "${run_outdir}" \
                        "${run_outdir}/16S${today}_full_tresults"
                    echo "[x] Finishing copying and compressing 16S results."
                    if [[ ${deliver_results_script} != "" ]]; then
                        echo
                        echo "[>] Starting delivery of results ..."
                        ./${deliver_results_script}
                        echo "[x] Finished delivery of results ..."
                    fi
                    echo
                fi
            fi
        fi
    done
done |& tee logs/trana-check-$(date +%Y%m%d-%H%M%S).log # &> /dev/null
