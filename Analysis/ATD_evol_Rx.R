# 1- Who changes ATD and Therapeutic class, esp. when Who is the previous prescriber
# 2- frequency table of mostly prescribed SSRI, ATD, Other class for those with more 3 months of continuous prescriptions
# 3- prop.table of first SSRI prescriber

rm(list=ls())

library(tidyverse)
library(haven)

# 1. load database
load("./sasdata1/collapsed_data_lastpu_45.RData")
all_ids <- collapsed_data$BEN_IDT_ANO

# Change class - prescriber ----
chge_ATD <- read_sas("./sasdata1/chgto_atd.sas7bdat") %>%
  filter(BEN_IDT_ANO %in% all_ids) %>%
  mutate(PSP_cur = case_when(PSP_cur %in% c(1,22,23) ~ "GP",
                             PSP_cur %in% c(17,33,75) ~ "Psych",
                                      TRUE ~ "Other"),
         PSP_next = case_when(PSP_next %in% c(1,22,23) ~ "GP",
                              PSP_next %in% c(17,33,75) ~ "Psych",
                             TRUE ~ "Other"),
         change = case_when(PSP_cur==PSP_next ~ 0, 
                            PSP_cur!=PSP_next ~ 1))
glm(change ~ PSP_cur * FIRST_ATD_DATE, data=chge_ATD, family=binomial) %>% summary
prop.table(table(chge_ATD$PSP_next))  
prop.table(table(chge_ATD$PSP_cur,chge_ATD$PSP_next),1)  %>% round(2) * 100

chge_CLA <- read_sas("./sasdata1/chgto_swi.sas7bdat") %>%
  filter(BEN_IDT_ANO %in% all_ids) %>%
  mutate(PSP_cur = case_when(PSP_cur %in% c(1,22,23) ~ "GP",
                             PSP_cur %in% c(17,33,75) ~ "Psych",
                             TRUE ~ "Other"),
         PSP_next = case_when(PSP_next %in% c(1,22,23) ~ "GP",
                              PSP_next %in% c(17,33,75) ~ "Psych",
                              TRUE ~ "Other"),
         change = case_when(PSP_cur==PSP_next ~ 0, 
                            PSP_cur!=PSP_next ~ 1))
prop.table(table(chge_CLA$PSP_cur,chge_CLA$PSP_next), 1)  %>% round(2) * 100
glm(change ~ PSP_cur * FIRST_SWI_DATE, data=chge_CLA, family=binomial) %>% summary
glm(FIRST_SWI_DATE ~ PSP_cur * change, data=chge_CLA, family=gaussian) %>% summary

# Mostly prescribed ----


# 2. Define Medication Class Lists
# IMPORTANT: Ensure these spellings match EXACTLY how they appear in the strings
ssri <- c("SERTRALINE", "PAROXETINE", "FLUOXETINE", "CITALOPRAM", 
          "ESCITALOPRAM", "FLUVOXAMINE")

atd_oth <- c("VENLAFAXINE", "DULOXETINE", "AMITRIPTYLINE", "MIRTAZAPINE", "VORTIOXETINE","DOSULEPINE" ,"DOXEPINE"    , "TIANEPTINE"  ,
             "AGOMELATINE",     "TRIMIPRAMINE"  ,"MAPROTILINE","IMIPRAMINE",
             "BUPROPION", "CLOMIPRAMINE", "MILNACIPRAN", "MIANSERINE", "MOCLOBEMIDE")

swi_cla <- c("LITHIUM", "VALPROATE", "ACIDE VALPROIQUE", "CARBAMAZEPINE", "GABAPENTINE", "LAMOTRIGINE",
             "LOXAPINE" ,       "METHYLPHENIDATE" ,"CLONAZEPAM"  ,    "VALPROMIDE" , "HALOPERIDOL"  ,   "PHENOBARBITAL" ,
             "QUETIAPINE", "OLANZAPINE", "LACOSAMIDE","MODAFINIL" ,"PERICIAZINE","ESLICARBAZEPINE",
             "ARIPIPRAZOLE", "AMISULPRIDE", "CLOZAPINE", "QUETIAPINE", "RISPERIDONE", "SULPIRIDE", "TIAPRIDE",  
             "PIPAMPERONE" ,    "PRIMIDONE" ,      "ZONISAMIDE"  ,    "CENOBAMATE"  ,    "PALIPERIDONE"  ,  "ZUCLOPENTHIXOL" , "PIMOZIDE"  ,     
             "ETHOSUXIMIDE" ,         "SOLRIAMFETOL",    "VIGABATRINE",
             "LEVETIRACETAM", "OXCARBAZEPINE", "TOPIRAMATE", "VALPROIQUE ACIDE")

# Combine them into a single lookup table for easier categorization
drug_lookup <- bind_rows(
  tibble(Drug = ssri,    Class = "Most_Freq_SSRI"),
  tibble(Drug = atd_oth, Class = "Most_Freq_NonSSRI"),
  tibble(Drug = swi_cla, Class = "Most_Freq_Other")
)


fn_find_frequent <- function(which_anal) {
# 3a. Prep base data (Filter > 90, Split, Clean)
long_data <- collapsed_data %>%
  filter(stop > 90) %>%
  separate_rows(unique_psy_meds, sep = ", ") %>%
  mutate(unique_psy_meds = trimws(unique_psy_meds)) %>%
  # Keep only which_anal med class e.g. SSRIs
  filter(unique_psy_meds %in% which_anal)

# 3b. Calculate Max Counts per Patient
patient_max_counts <- long_data %>%
  count(BEN_IDT_ANO, unique_psy_meds, name = "Drug_Count") %>%
  group_by(BEN_IDT_ANO) %>%
  # Find the highest frequency was prescribed for this patient
  mutate(Max_Freq = max(Drug_Count)) %>%
  ungroup()

# 3c. Identify Winners and calculate weights
tied_winners <- patient_max_counts %>%
  # Filter keep ONLY rows that match the Max_Freq
  filter(Drug_Count == Max_Freq) %>%
  group_by(BEN_IDT_ANO) %>%
  # Calculate weight: 1 / (number of tied winners)
  mutate(Num_Winners = n(),
         Weight = 1 / Num_Winners) %>%
  ungroup() %>%
  select(BEN_IDT_ANO, unique_psy_meds, Weight, Max_Freq)

# 3d. Pivot Wider (Create columns for every med)
wide_fractional <- tied_winners %>%
  pivot_wider(
    id_cols = BEN_IDT_ANO,
    names_from = unique_psy_meds,
    values_from = Weight,
    values_fill = 0 # Fill 0 if patient didn't take this med as most freq
  )

# # 3e. Handle Imputation (Patients with NO qualifying SSRIs)
# all_qualifying_ids <- collapsed_data %>% filter(stop > 90) %>% pull(BEN_IDT_ANO)
# 
# # Identify IDs present in long_data (had an SSRI) vs those missing (need impute)
# ids_with_ssri <- wide_fractional$BEN_IDT_ANO
# ids_needing_impute <- setdiff(all_qualifying_ids, ids_with_ssri)
# 
# # Create dataframe for imputed patients
# imputed_df <- tibble(
#   BEN_IDT_ANO = ids_needing_impute) %>%
#   #BEN_IDT_ANO = collapsed_data$BEN_IDT_ANO) %>%
#   
#   left_join(collapsed_data %>% select(BEN_IDT_ANO, PHA_ATC_LIB), by = "BEN_IDT_ANO") %>%
#   # Add all SSRI columns filled with 0
#   mutate(!!!setNames(rep(0, length(ssri)), ssri)) %>%
#   rename(Imputed_Source = PHA_ATC_LIB)

# 3f. Final Combine and Column Ordering
# final_table <- bind_rows(wide_fractional, imputed_df) %>%
#   # Ensure correct column ordering (ID, then alphabetical SSRIs, then Impute source)
#   select(BEN_IDT_ANO, all_of(sort(ssri)), starts_with("Imputed_Source")) %>%
#   # Arrange by ID for cleanliness
#   arrange(BEN_IDT_ANO)
}

final_ssri <- fn_find_frequent(which_anal = ssri)
final_atd <- fn_find_frequent(which_anal = atd_oth)
final_oth <- fn_find_frequent(which_anal = swi_cla)


fn_produce_summary <- function(final_data) {
  
  which_meds <- colnames(final_data %>% select(-BEN_IDT_ANO))
  # --- Summarization Process ---
  final_summary <- final_data %>%
    # 1. Select only the meds columns to summarize
    select(all_of(which_meds)) %>%
    
    # 2. Sum the weights for each column (Effective N)
    summarise(across(everything(), sum, na.rm = TRUE)) %>%
    
    # 3. Pivot longer to make it a clean list of Drugs vs Counts
    pivot_longer(
      cols = everything(),
      names_to = "Meds",
      values_to = "Effective_N"
    ) %>%
    
    # 4. Calculate Percentage
    # We use nrow(final_date) to get the total number of patients
    mutate(
      Total_Patients = nrow(final_data),
      Percentage = (Effective_N / Total_Patients) * 100
    ) %>%
    
    # 5. Ordering: arrange by Percentage descending
    arrange(desc(Percentage)) %>%
    
    # Optional: Clean up appearance
    mutate(Percentage = round(Percentage, 2))
}

First_summary <- prop.table(table(First_SSRI$Imputed_Source))
ssri_summary <- fn_produce_summary(final_data = final_ssri)
atd_oth_summary <- fn_produce_summary(final_data = final_atd)
swi_cla_summary <- fn_produce_summary(final_data = final_oth)

# First SSRI ----
First_SSRI <- tibble(
  #BEN_IDT_ANO = ids_needing_impute) %>%
  BEN_IDT_ANO = collapsed_data$BEN_IDT_ANO) %>%
  
  left_join(collapsed_data %>% select(BEN_IDT_ANO, PHA_ATC_LIB), by = "BEN_IDT_ANO") %>%
  # Add all SSRI columns filled with 0
  mutate(!!!setNames(rep(0, length(ssri)), ssri)) %>%
  rename(Imputed_Source = PHA_ATC_LIB)




#stop here
stop()


# first trial ----

# 3. Data Processing
# 3a. Prep lookup for imputation (unique SSRI names)
ssri_lookup <- drug_lookup %>% filter(Class == "Most_Freq_SSRI") %>% pull(Drug)

# 3b. Filter, Split, Categorize, and Count (All patients > 90 days)
raw_counts <- collapsed_data %>%
  filter(stop > 90) %>%
  separate_rows(unique_psy_meds, sep = ", ") %>%
  mutate(unique_psy_meds = trimws(unique_psy_meds)) %>%
  left_join(drug_lookup, by = c("unique_psy_meds" = "Drug"))

# 3c. Identify uncategorized drugs before dropping them (Unchanged)
uncategorized <- raw_counts %>%
  filter(is.na(Class) & !is.na(unique_psy_meds)) %>%
  pull(unique_psy_meds) %>%
  unique()

# 3d. Aggregate to find Most Frequent per patient per class
# NOTE: We keep all classes here, including NA matches to ensure we capture
# patients who took meds but none were in the lookup lists.
ranked_usage <- raw_counts %>%
  count(BEN_IDT_ANO, Class, unique_psy_meds) %>%
  group_by(BEN_IDT_ANO, Class) %>%
  slice_max(n, n = 1, with_ties = FALSE) %>% # Top drug per class
  ungroup() %>%
  filter(!is.na(Class)) # Remove the NAs generated by unknown meds

# 3e. Pivot wider and split into SSRI vs Others
# We need to handle SSRIs separately to perform the imputation
temp_wide <- ranked_usage %>%
  pivot_wider(
    id_cols = BEN_IDT_ANO,
    names_from = Class,
    values_from = unique_psy_meds
  )

# Initialize vectors to hold the final IDs and columns
# Pre-filling with NAs handles patients who had NO meds in the lookup list at all
final_ids <- (collapsed_data %>% filter(stop > 90) %>% pull(BEN_IDT_ANO))
final_Most_Freq_NonSSRI <- rep(NA, length(final_ids))
final_Most_Freq_Other <- rep(NA, length(final_ids))
final_Most_Freq_SSRI <- rep(NA, length(final_ids))

# Create lookup tables from temp_wide for fast merging
non_ssri_lookup <- temp_wide %>% select(BEN_IDT_ANO, Most_Freq_NonSSRI)
other_lookup <- temp_wide %>% select(BEN_IDT_ANO, Most_Freq_Other)
ssri_calculated_lookup <- temp_wide %>% select(BEN_IDT_ANO, Most_Freq_SSRI)

# 3f. Perform the Imputation Logic
final_table <- tibble(BEN_IDT_ANO = final_ids) %>%
  # 1. Merge calculated NonSSRI and Other columns
  left_join(non_ssri_lookup, by = "BEN_IDT_ANO") %>%
  left_join(other_lookup, by = "BEN_IDT_ANO") %>%
  # 2. Merge calculated SSRIs
  left_join(ssri_calculated_lookup, by = "BEN_IDT_ANO") %>%
  # 3. Join original data to get PHA_ATC_LIB for imputation
  left_join(collapsed_data %>% select(BEN_IDT_ANO, PHA_ATC_LIB), by = "BEN_IDT_ANO") %>%
  # 4. Create the final SSRI column with ifelse imputation
  mutate(Final_Most_Freq_SSRI = ifelse(
    is.na(Most_Freq_SSRI),    # If calculated SSRI is NA
    PHA_ATC_LIB,              # Fill with PHA_ATC_LIB
    Most_Freq_SSRI            # Otherwise keep calculated
  )) %>%
  # 5. Clean up columns
  select(BEN_IDT_ANO, 
         Most_Freq_SSRI = Final_Most_Freq_SSRI, 
         Most_Freq_NonSSRI, 
         Most_Freq_Other)


# 4. Output Results

# Print the resulting database
print("--- Final Processed Database ---")
print(final_table)

# Print missing treatments to console
print("--- Treatments NOT found in provided lists ---")
if(length(uncategorized) > 0) {
  print(uncategorized)
} else {
  print("All treatments were successfully categorized.")
}


## ties for ssris ----
ties_display <- collapsed_data %>%
  # 1. Filter patients
  filter(stop > 90) %>%
  # 2. Split multi-drug strings
  separate_rows(unique_psy_meds, sep = ", ") %>%
  mutate(unique_psy_meds = trimws(unique_psy_meds)) %>%
  # 3. Keep only drugs belonging to the target class
  filter(unique_psy_meds %in% ssri) %>%
  # 4. Count frequency of each drug per patient
  count(BEN_IDT_ANO, unique_psy_meds, name = "Frequency") %>%
  # 5. Group by patient to analyze counts within patient
  group_by(BEN_IDT_ANO) %>%
  # 6. Calculate the maximum frequency found for that patient
  mutate(Max_Freq = max(Frequency)) %>%
  # 7. Keep only rows where the drug's frequency equals the patient's max frequency
  filter(Frequency == Max_Freq) %>%
  # 8. Count how many drugs are tied at that maximum frequency
  mutate(Num_Tied_Drugs = n()) %>%
  # 9. Filter to keep only patients who have more than 1 drug tied for max frequency
  filter(Num_Tied_Drugs > 1) %>%
  # Cleanup columns for nice display
  select(BEN_IDT_ANO, Tied_Drug = unique_psy_meds, Count = Frequency) %>%
  arrange(BEN_IDT_ANO, Tied_Drug)

print("--- Patients with ties in 'SSRIs' counts ---")
if(nrow(ties_display) > 0) {
  print(ties_display)
} else {
  print("No ties detected among patients passing the filter in this class.")
}


## ties for atd ----
ties_display <- collapsed_data %>%
  # 1. Filter patients
  filter(stop > 90) %>%
  # 2. Split multi-drug strings
  separate_rows(unique_psy_meds, sep = ", ") %>%
  mutate(unique_psy_meds = trimws(unique_psy_meds)) %>%
  # 3. Keep only drugs belonging to the target class
  filter(unique_psy_meds %in% atd_oth) %>%
  # 4. Count frequency of each drug per patient
  count(BEN_IDT_ANO, unique_psy_meds, name = "Frequency") %>%
  # 5. Group by patient to analyze counts within patient
  group_by(BEN_IDT_ANO) %>%
  # 6. Calculate the maximum frequency found for that patient
  mutate(Max_Freq = max(Frequency)) %>%
  # 7. Keep only rows where the drug's frequency equals the patient's max frequency
  filter(Frequency == Max_Freq) %>%
  # 8. Count how many drugs are tied at that maximum frequency
  mutate(Num_Tied_Drugs = n()) %>%
  # 9. Filter to keep only patients who have more than 1 drug tied for max frequency
  filter(Num_Tied_Drugs > 1) %>%
  # Cleanup columns for nice display
  select(BEN_IDT_ANO, Tied_Drug = unique_psy_meds, Count = Frequency) %>%
  arrange(BEN_IDT_ANO, Tied_Drug)

print("--- Patients with ties in 'ATD OTH' counts ---")
if(nrow(ties_display) > 0) {
  print(ties_display)
} else {
  print("No ties detected among patients passing the filter in this class.")
}



## ties for oth ----
ties_display <- collapsed_data %>%
  # 1. Filter patients
  filter(stop > 90) %>%
  # 2. Split multi-drug strings
  separate_rows(unique_psy_meds, sep = ", ") %>%
  mutate(unique_psy_meds = trimws(unique_psy_meds)) %>%
  # 3. Keep only drugs belonging to the target class
  filter(unique_psy_meds %in% swi_cla) %>%
  # 4. Count frequency of each drug per patient
  count(BEN_IDT_ANO, unique_psy_meds, name = "Frequency") %>%
  # 5. Group by patient to analyze counts within patient
  group_by(BEN_IDT_ANO) %>%
  # 6. Calculate the maximum frequency found for that patient
  mutate(Max_Freq = max(Frequency)) %>%
  # 7. Keep only rows where the drug's frequency equals the patient's max frequency
  filter(Frequency == Max_Freq) %>%
  # 8. Count how many drugs are tied at that maximum frequency
  mutate(Num_Tied_Drugs = n()) %>%
  # 9. Filter to keep only patients who have more than 1 drug tied for max frequency
  filter(Num_Tied_Drugs > 1) %>%
  # Cleanup columns for nice display
  select(BEN_IDT_ANO, Tied_Drug = unique_psy_meds, Count = Frequency) %>%
  arrange(BEN_IDT_ANO, Tied_Drug)

print("--- Patients with ties in 'Other Class' counts ---")
if(nrow(ties_display) > 0) {
  print(ties_display)
} else {
  print("No ties detected among patients passing the filter in this class.")
}
