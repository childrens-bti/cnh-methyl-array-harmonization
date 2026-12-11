class: CommandLineTool
cwlVersion: v1.2
id: merge_methyl_matrices
doc: |-
  Intersect probe sets and merge per-array methylation matrices, joining sample
  columns across input batches. A single input batch is left unchanged.
  Sample QC metadata is required for every array/batch. Inputs with conflicting
  normalization methods or incorrect array type metadata are rejected.

requirements:
- class: InlineJavascriptRequirement
- class: DockerRequirement
  dockerPull: pgc-images.sbgenomics.com/childrens-bti/methyl-harmonization-cwl:v1.1.0
- class: ResourceRequirement
  ramMin: $(inputs.ram * 1000)
- class: InitialWorkDirRequirement
  listing:
  - entryname: 02-merge-methyl-matrices.R
    writable: false
    entry:
      $include: ../scripts/02-merge-methyl-matrices.R
  - $(inputs.methylation_files)
baseCommand: [Rscript, --vanilla, 02-merge-methyl-matrices.R]
arguments:
- prefix: --output_dir
  valueFrom: .
inputs:
  ram: { type: 'int?', default: 32, doc: "GB of RAM to allocate to the task." }
  run_merge:
    type: boolean
    default: true
    doc: "Workflow control input; the merge step runs only when this is true."
  methylation_files:
    type: 'File[]'
    doc: "For every input array/batch, supply beta-values-masked, m-values-masked, m-values-unmasked, cn-values, p-values, and sample-qc parquet files from preprocess_illumina_arrays. Sample QC files must contain normalization_method and array_type; older files must be regenerated. QC metadata is checked but is not merged."
  output_basename:
    type: string
    inputBinding:
      prefix: --output_prefix
  input_prefixes:
    type: 'string[]?'
    doc: "List of output basenames from preprocess_illumina_arrays tasks being merged."
    inputBinding:
      prefix: --input_prefix
      itemSeparator: ','
outputs:
  merged_values:
    type: 'File[]'
    outputBinding:
      glob:
      - '*-IlluminaHumanMethylationEPICv1-EPICv2-methyl-*.parquet'
      - '*-IlluminaHumanMethylationEPICv1-EPICv2-450k-methyl-*.parquet'
      - '*-IlluminaHumanMethylationEPICv1-450k-methyl-*.parquet'
      - '*-IlluminaHumanMethylationEPICv2-450k-methyl-*.parquet'
      - '*-IlluminaHumanMethylationEPIC-merged-methyl-*.parquet'
      - '*-IlluminaHumanMethylationEPICv2-merged-methyl-*.parquet'
      - '*-IlluminaHumanMethylation450k-merged-methyl-*.parquet'
