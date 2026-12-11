class: CommandLineTool
cwlVersion: v1.2
id: preprocess_illumina_arrays
doc: |-
  Preprocess raw Illumina Infinium HumanMethylation BeadArrays (450k, EPIC, and EPICv2)
  intensities using minfi into usable methylation measurements (Beta and M values)
  and copy number (cn-values) for OpenPedCan. Also extract identity SNP probe
  betas and detection p-values, and estimate tumor purity for supported arrays.

requirements:
- class: InlineJavascriptRequirement
- class: ShellCommandRequirement
- class: DockerRequirement
  dockerPull: pgc-images.sbgenomics.com/childrens-bti/methyl-harmonization-cwl:v1.1.0
- class: ResourceRequirement
  ramMin: $(inputs.ram * 1000)
  coresMin: $(inputs.cores)
- class: InitialWorkDirRequirement
  listing:
  - entryname: 01-preprocess-illumina-arrays.R
    writable: false
    entry:
      $include: ../scripts/01-preprocess-illumina-arrays.R
baseCommand: [Rscript, --vanilla, 01-preprocess-illumina-arrays.R]
arguments:
- position: 99
  prefix: ''
  shellQuote: false
  valueFrom: |
    1>&2
inputs:
  input_idats_dir: { type: Directory, loadListing: shallow_listing, inputBinding: { prefix: "--base_dir", position: 1 }, doc: "Directory containing the IDATs to process." }
  output_basename: { type: 'string', doc: "Prefix string for output file name.", inputBinding: { position: 1, prefix: "--output_basename"} }
  manifest_file: {type: File, inputBinding: { prefix: "--manifest_file", position: 1 }, doc: "Manifest file containing 'file_name' and 'Bioassay_ID' columns. Optional 'sample_type' values of 'Normal' (case-insensitive) exclude samples from tumor purity estimation; without this column, purity is estimated for every sample."}
  funnorm:
    type: 'boolean?'
    inputBinding:
      prefix: "--funnorm"
      position: 1
      valueFrom: '$(self ? "TRUE" : "FALSE")'
    doc: "Whether to use funnorm for normalization. Use the same setting for all array types and batches that will be merged."
  snp_filter:
    type: 'boolean?'
    inputBinding:
      prefix: "--snp_filter"
      position: 1
      valueFrom: '$(self ? "TRUE" : "FALSE")'
    doc: "Whether to drop probes containing SNPs at the CpG interrogation or single nucleotide extension. Identity SNP probe outputs are independent of this setting."
  ram: { type: 'int?', default: 32, doc: "GB of RAM to allocate to the task." }
  cores: { type: 'int?', default: 16, inputBinding: { prefix: "--n_cores", position: 1 }, doc: "Minimum reserved number of CPU cores for the task." }
outputs:
  beta_values:
    type: File
    outputBinding:
      glob: '*-methyl-beta-values-masked.parquet'
  m_values_unmasked:
    type: File
    outputBinding:
      glob: '*-methyl-m-values-unmasked.parquet'
  m_values_masked:
    type: File
    outputBinding:
      glob: '*-methyl-m-values-masked.parquet'
  cn_values:
    type: File
    outputBinding:
      glob: '*-methyl-cn-values.parquet'
  p_values:
    type: File
    outputBinding:
      glob: '*-methyl-p-values.parquet'
  sample_qc:
    type: File
    doc: "Per-sample fraction of probes failing detection, with normalization_method and array_type metadata required by merge_methyl_matrices."
    outputBinding:
      glob: '*-methyl-sample-qc.parquet'
  snp_betas:
    type: File
    doc: "Identity SNP probe betas for sample identity comparisons."
    outputBinding:
      glob: '*-methyl-snps.parquet'
  snp_p_values:
    type: File
    doc: "Detection p-values for identity SNP probe measurements."
    outputBinding:
      glob: '*-methyl-snp-p-values.parquet'
  purity:
    type: 'File?'
    doc: "RFpurify ABSOLUTE and ESTIMATE tumor purity estimates with model probe imputation counts. Absent for unsupported arrays, missing RFpurify, or batches containing only normal samples."
    outputBinding:
      glob: '*-methyl-purity.parquet'
  rg_set:
    type: File
    outputBinding:
      glob: '*-rg-set.qs2'
  zero_mad:
    type: 'File?'
    outputBinding:
      glob: '*-zero-mad.txt'
