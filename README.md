# cnh-methyl-array-harmonization

CWL tools and R scripts for preprocessing raw Illumina Infinium HumanMethylation
BeadArray IDAT files (450k, EPIC/EPICv1, EPICv2) into harmonized methylation
measurements — beta values, M values, copy-number values, and detection
p-values — using [minfi](https://bioconductor.org/packages/release/bioc/html/minfi.html).
Preprocessing also produces sample QC metadata, identity SNP measurements,
and optional tumor purity estimates. Multiple batches of the same array type,
or batches from different supported array types, can be merged by intersecting
their probe sets and joining their sample columns.

## Pipeline

| Step | Script | CWL tool | Purpose |
|---|---|---|---|
| 1 | [`scripts/00-unzip-and-sort.R`](scripts/00-unzip-and-sort.R) | [`tools/unzip_and_sort_files.cwl`](tools/unzip_and_sort_files.cwl) | Decompresses IDATs while preserving compressed originals, sorts them into per-array-type directories, and removes temporary staging copies. |
| 2 | [`scripts/01-preprocess-illumina-arrays.R`](scripts/01-preprocess-illumina-arrays.R) | [`tools/preprocess_illumina_arrays.cwl`](tools/preprocess_illumina_arrays.cwl) | Reads one array type, drops samples with zero MAD in either control channel, normalizes with `preprocessFunnorm` or `preprocessQuantile`, optionally filters SNP-associated CpG probes, and writes methylation matrices, QC metadata, identity SNP measurements, optional purity estimates, and the QC-filtered `RGChannelSet`. |
| 3 | [`scripts/02-merge-methyl-matrices.R`](scripts/02-merge-methyl-matrices.R) | [`tools/merge_methyl_matrices.cwl`](tools/merge_methyl_matrices.cwl) | Validates batch metadata and sample schemas, intersects probes, and merges sample columns. For cross-array merges, selects one EPICv2 replicate per CpG using detection p-values. A single batch of a single array type exits successfully without creating merged files. |

[`workflows/methylation-preprocessing.cwl`](workflows/methylation-preprocessing.cwl)
is **deprecated** — run the tools individually instead. Workflow usability
work is tracked in
[issue #5](https://github.com/childrens-bti/cnh-methyl-array-harmonization/issues/5).

### Supported arrays

The supported preprocessing and merge inputs are 450k, EPIC/EPICv1, and EPICv2.
Sorting also recognizes 27k, Allergy, HorvathMammalMethylChip40, and unknown
arrays. Allergy preprocessing is expected to fail because the current container
lacks its manifest and annotation. Although the Dockerfile includes 27k packages, 27k is excluded
from purity estimation and merging. The local shell driver only preprocesses
450k, EPICv1, and EPICv2 directories.

### Preprocessing outputs

Per-array filenames use `<output_basename>-<array_type>` as their prefix.

| Output | Filename suffix | Contents |
|---|---|---|
| Methylation matrices | `-methyl-beta-values-masked.parquet`, `-methyl-m-values-masked.parquet`, `-methyl-m-values-unmasked.parquet`, `-methyl-cn-values.parquet` | Probe measurements with `ProbeID` and sample columns named by `Bioassay_ID`. |
| Detection p-values | `-methyl-p-values.parquet` | Per-probe, per-sample detection p-values. |
| Sample QC | `-methyl-sample-qc.parquet` | `Bioassay_ID`, `frac_failed_probes`, `normalization_method`, and `array_type`. |
| Identity SNP betas | `-methyl-snps.parquet` | Raw identity SNP probe betas for comparisons with genomic data; independent of `snp_filter`. |
| Identity SNP detection p-values | `-methyl-snp-p-values.parquet` | Detection p-values for the identity SNP measurements. |
| Tumor purity (optional) | `-methyl-purity.parquet` | RFpurify ABSOLUTE and ESTIMATE predictions, array type, model probe count, and imputed probe count. |
| Raw array object | `-rg-set.qs2` | QC-filtered `RGChannelSet`. |
| Excluded samples (optional) | `-zero-mad.txt` | Samples excluded because either control channel has zero MAD. |

Purity uses raw Illumina-offset betas before normalization and CpG SNP
filtering. EPICv2 model probes missing from the array are filled with 0.5;
the output records the imputed probe count. Purity output is absent when the
array is unsupported by RFpurify, RFpurify is unavailable, or all retained
samples are marked normal. SNP, QC, and purity outputs remain per-array;
the merge step does not combine them.

### Merge inputs

For every array/batch being merged, supply all six parquet files:
`beta-values-masked`, `m-values-masked`, `m-values-unmasked`, `cn-values`,
`p-values`, and `sample-qc`. Missing files cause merging to fail. QC files must
contain `normalization_method` and `array_type`; regenerate older QC files by
rerunning preprocessing. All batches and array types must use the same
`funnorm` setting. The merge also rejects inconsistent array metadata,
duplicate sample IDs, and inconsistent sample columns across matrix types.

## Usage

### Locally, via `run-preprocess-illumina-arrays.sh`

```bash
./run-preprocess-illumina-arrays.sh \
    --manifest_file  MANIFEST.tsv \
    --input_dir      /path/to/raw/idats \
    --output_dir     outputs/ \
    --output_prefix  my-cohort
```

- `--manifest_file` must contain `file_name` and `Bioassay_ID` columns. If a
  compressed file is unavailable, sorting uses `unzipped_file_name` when
  provided, otherwise it derives the filename by removing `.gz` from
  `file_name`. Current runs preserve the compressed originals.
- Optional `sample_type` values of `Normal` (case-insensitive) exclude those
  samples from purity estimation. Without this column, purity is estimated
  for every retained sample, with a warning that normals may be included.
- The script sorts IDATs by array type, preprocesses whichever of
  EPICv2/EPICv1/450k are present (skipping missing or empty directories), and
  invokes merging. A single supported array batch creates no merged files;
  no supported array batches causes merging to fail. The driver uses
  `funnorm=TRUE`, `snp_filter=TRUE`, and four cores.
- Requires R (see [Docker](#docker) below for the pinned package set) with
  `optparse`, `tidyverse`, `R.utils`, `illuminaio`, `BiocParallel`, `minfi`,
  `qs2`, `arrow`, `matrixStats`, and the relevant array manifests/annotations
  installed. Tumor purity estimation additionally requires `RFpurify` and
  its `randomForest` dependency.

### Via CWL

Each tool in [`tools/`](tools/) can be run independently with `cwltool`
(installed via [`envs/cwl_env.yml`](envs/cwl_env.yml)). No job YAML file is
needed — `cwltool` auto-generates a `--<input_id>` flag for every input a
tool declares, so inputs are passed directly on the command line:

The following commands run the individual CWL tools for a cohort containing
both EPICv1 and 450k arrays.
`--outdir` controls where `cwltool` collects each task's outputs; the
`output_basename` is a filename prefix within the task.

```bash
conda env create -f envs/cwl_env.yml
conda activate cwl_env

cwltool --outdir outputs/sorted tools/unzip_and_sort_files.cwl \
    --input_idats_dir /path/to/raw/idats \
    --manifest_file   MANIFEST.tsv \
    --output_basename my-cohort-sorted-idats

cwltool --outdir outputs/epic tools/preprocess_illumina_arrays.cwl \
    --input_idats_dir outputs/sorted/my-cohort-sorted-idats_output_dir/IlluminaHumanMethylationEPIC \
    --manifest_file   MANIFEST.tsv \
    --funnorm \
    --output_basename my-cohort

cwltool --outdir outputs/450k tools/preprocess_illumina_arrays.cwl \
    --input_idats_dir outputs/sorted/my-cohort-sorted-idats_output_dir/IlluminaHumanMethylation450k \
    --manifest_file   MANIFEST.tsv \
    --funnorm \
    --output_basename my-cohort

# Pass all six required files for each array type.
methylation_inputs=()
for data_type in beta-values-masked m-values-masked m-values-unmasked cn-values p-values sample-qc; do
    methylation_inputs+=(
        --methylation_files "outputs/epic/my-cohort-IlluminaHumanMethylationEPIC-methyl-${data_type}.parquet"
        --methylation_files "outputs/450k/my-cohort-IlluminaHumanMethylation450k-methyl-${data_type}.parquet"
    )
done

cwltool --outdir outputs/merged tools/merge_methyl_matrices.cwl \
    "${methylation_inputs[@]}" \
    --output_basename my-cohort
```

For separately preprocessed batches with different basenames, repeat
`--input_prefixes` for each basename and supply all six files per array/batch.
If `input_prefixes` is omitted, the merge searches for files prefixed by
`output_basename`.

Run `cwltool tools/<tool>.cwl --help` to see every input a given tool
accepts (including optional ones like `funnorm`, `snp_filter`, `ram`, and
`cores`).

### Suggested CAVATICA instances for preprocessing

Use these successful December 2026 runs from
[ITT-1406](https://cavatica.sbgenomics.com/u/childrens-bti/rokita-itt-1406)
and [ITT-1429](https://cavatica.sbgenomics.com/u/childrens-bti/fonseca-itt-1429)
as starting points for sizing `preprocess_illumina_arrays` tasks. Each row
links to its completed task; all used `funnorm=TRUE`.

| Source task | Array type | Input samples | `ram` (GB requested) | `cores` | Suggested AWS instance |
|---|---|---|---|---|---|
| [ITT-1406 EPICv2](https://cavatica.sbgenomics.com/u/childrens-bti/rokita-itt-1406/tasks/3a8f5b31-fc2b-453a-81ca-04a2534d22da) | EPICv2 | 58 | 32 | 16 | `c5.4xlarge` |
| [ITT-1429 450k](https://cavatica.sbgenomics.com/u/childrens-bti/fonseca-itt-1429/tasks/306762ed-da16-4524-bdb8-1022c867e86b) | 450k | 93 | 32 | 16 | `c5.4xlarge` |
| [ITT-1429 EPICv2](https://cavatica.sbgenomics.com/u/childrens-bti/fonseca-itt-1429/tasks/4d6063dd-5ff4-4e22-aa58-89fd77733437) | EPICv2 | 944 | 512 | 16 | `r5.24xlarge` |
| [ITT-1406 EPIC](https://cavatica.sbgenomics.com/u/childrens-bti/rokita-itt-1406/tasks/e1127037-9d16-4ef7-a3d0-0907b8b7de43) | EPIC/EPICv1 | 2,002 | 512 | 16 | `r5.24xlarge` |
| [ITT-1429 EPIC](https://cavatica.sbgenomics.com/u/childrens-bti/fonseca-itt-1429/tasks/c2342b30-ca86-4fc2-92ee-e84d40544046) | EPIC/EPICv1 | 4,288 | 1,024 | 2 | `x2iedn.8xlarge` |

Sample counts are per array-type task, before zero-MAD filtering, with each
Red/Grn IDAT pair counted as one sample. ITT-1429 retained 937 EPICv2 samples
and 4,286 EPIC samples; the other rows retained all input samples.

RAM values are the configured CWL `ram` inputs, rather than measured peak
usage or total instance memory. Memory needs vary with array type, sample
count, normalization, and parallelism; these observations provide sizing
examples rather than validated limits for other cohorts.

For the larger runs, explicitly select the suggested instance in CAVATICA
along with the listed `ram` and `cores` inputs. The successful `r5.24xlarge`
and `x2iedn.8xlarge` tasks used an AWS instance hint; automatic scheduling
failed for some earlier high-memory requests. The 4,288-sample EPIC run
used two cores, which also sets the R detection p-value worker count.

## Docker

[`Dockerfile`](Dockerfile) builds an `rocker/r-ver:4.6.1`-based image with
`optparse`, `tidyverse`, `R.utils`, `qs2`, and `arrow` pinned to exact CRAN
versions. It installs `minfi`, `illuminaio`, `BiocParallel`, array manifests
and annotations using Bioconductor release 3.23 (matched to R 4.6), along
with `matrixStats` and `randomForest`. RFpurify is installed from
[`mwsill/RFpurify`](https://github.com/mwsill/RFpurify) at commit
`81db9a15a51419790e3a09e04e6dd77af6a11615`, with build checks for the package
and both prediction models.

The three CWL tools currently reference this image via `dockerPull`:

```
pgc-images.sbgenomics.com/childrens-bti/methyl-harmonization-cwl:v1.1.0
```

Dockerfile changes require rebuilding and publishing the image.

## Repository Structure

```
cnh-methyl-array-harmonization
├── tools/                   # CWL CommandLineTool definitions
├── scripts/                 # R scripts run by the CWL tools
├── workflows/                # Deprecated end-to-end CWL workflow
├── run-preprocess-illumina-arrays.sh  # Local (non-CWL) pipeline driver
├── Dockerfile
├── data/                    # Input data to run on
├── manifests/               # Manifest files (file_name/Bioassay_ID)
├── outputs/                 # Tool output files
├── envs/                    # Conda environment for local cwltool testing
├── README.md
├── LICENSE
└── .gitignore
```

## Maintainer

BTI Bioinformatics Core @ Children's National Hospital
