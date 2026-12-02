# Start Proc ----
rm(list=ls())

library(haven)
library(data.table)
library(dplyr)
library(lubridate)
library(stringr)
library(purrr)
library(ggplot2)
library(survival)
library(tidyr)

grace <- 45
LM_start <- 0 
LM_end <- 365 
clean <- FALSE
LM_end_anal <- "_lastpu_" #"_lastpu_" "_lastatd_" "_lastsri_" 
filename <- paste0("./sasdata1/merged_checks_recode6" , LM_end_anal , grace, ".sas7bdat")# 

# Antipsychotics
APsych <- c(
  "AMISULPRIDE", "ARIPIPRAZOLE", "CLOZAPINE", "OLANZAPINE", 
  "QUETIAPINE", "RISPERIDONE", "SULPIRIDE", "TIAPRIDE"
)

# Antidepressants
ATD <- c(
  "CITALOPRAM", "CLOMIPRAMINE", "ESCITALOPRAM", "FLUOXETINE", 
  "FLUVOXAMINE", "MILNACIPRAN", "MIRTAZAPINE", "MOCLOBEMIDE", 
  "PAROXETINE", "SERTRALINE", "TIANEPTINE", "VENLAFAXINE"
)

# Antiepileptics / Mood Stabilizers
AEpi <- c(
  "ACIDE VALPROIQUE", "CARBAMAZEPINE", "GABAPENTINE", "LAMOTRIGINE", 
  "LEVETIRACETAM", "OXCARBAZEPINE", "TOPIRAMATE", "VALPROIQUE ACIDE"
)

# Anxiolytics
Anx <- c(
  "ALPRAZOLAM", "BROMAZEPAM", "DIAZEPAM", "HYDROXYZINE", 
  "LORAZEPAM", "PRAZEPAM"
)

# Hypnotics and Sedatives
HypSed <- c(
  "LOPRAZOLAM", "LORMETAZEPAM", "ZOLPIDEM", "ZOPICLONE"
)


#merged_checks_recode ----
#explore #cols, col names, unique values, tables, NA/distributions; NA in ID and col; 
#obvious recode (1,2,3 to More than etc ... inc. na_if, make categ)

merged_checks_recode <- read_sas(filename) 

if (clean) {

  
  tmp_rip_first <- merged_checks_recode %>%
    # Select ID and the variable of interest
    select(ben_idt_ano, RIP_0_Length, RIP_2_Length) 
  
glimpse(merged_checks_recode)
date_id_too_many_col <- c("ben_idt_ano", "BEN_RES_DPT", "MAX_TRT_DTD", "BEN_DCD_DTE", #"BEN_RES_COM","depcom",, "next_exe_date", "EXE_SOI_DTD"
                          #"PHA_ATC_CLA",  "PHA_ATC_LIB", "net_qsn", "PHA_FRM_LIB", "PSP_SPE_COD" ,
                          #"PSP_ACT_NAT", "RGO_ASU_NAT", "RGM_COD", "RGM_GRG_COD" ,
                          #"Lead_Prescriber", "_prev_psp", 
                          #"all_n06ab", "all_n06a", "has_n06ab", 
                          "DT_FIRST_AD",  "unique_psy_meds")
lapply(merged_checks_recode %>% select(-all_of(date_id_too_many_col)), unique)
colSums(is.na(merged_checks_recode))
merged_checks_recode %>%
  count(PSP_SPE_COD, sort = TRUE)
View(merged_checks_recode)
tmp <- merged_checks_recode %>%
  select(ben_idt_ano, DT_FIRST_AD, BEN_DCD_DTE, MAX_TRT_DTD, calc_stop, RIP_0_Length, CumulAnx, CumulOtherMeds, CumulGP,
         CumulNonMed, CumulOtherMed, CumulPsych) #%>% filter(BEN_IDT_ANO=="B--Cu_dnPMU7V2awV")

# Identify non-numeric columns
non_numeric_cols <- merged_checks_recode %>% 
  select(-all_of(date_id_too_many_col)) %>%
  select(where(~ !is.numeric(.))) %>% 
  names()

# Loop through and print frequency tables including NA counts
for (col in non_numeric_cols) {
  cat("\n==============================\n")
  cat("Percentage Table for:", col, "\n")
  cat("==============================\n")
  
  # Convert to percentage and round to 2 decimal places for readability
  pct_table <- prop.table(table(merged_checks_recode[[col]], useNA = "always")) * 100
  print(round(pct_table, 2))
}

# Summary statistics for all numeric columns
numeric_summary <- merged_checks_recode %>% 
  select(-all_of(date_id_too_many_col)) %>%
  select(where(is.numeric)) %>% 
  summary()

print(numeric_summary)


# Identify numeric columns
numeric_cols <- merged_checks_recode %>% 
  select(-all_of(date_id_too_many_col)) %>%
  select(where(is.numeric)) %>% 
  names()

# Generate histograms for each numeric column
for (col in numeric_cols) {
  p <- ggplot(merged_checks_recode, aes(x = .data[[col]])) +
    geom_histogram(bins = 30, fill = "#2c3e50", color = "white") +
    theme_minimal() +
    labs(
      title = paste("Histogram of", col), 
      x = col, 
      y = "Frequency"
    )
  
  print(p)
}
}

#recode CRTO variables
merged_checks_recode <- merged_checks_recode %>%
  mutate(
    TPS_SED = {
      # 1. Extract all TPS_ANX_ and TPS_HYP_ columns and convert non-"No" values to numeric
      mat <- across(
        starts_with(c("TPS_ANX_", "TPS_HYP_")),
        ~ suppressWarnings(as.numeric(as.character(.x)))
      )
      
      # 2. Compute row-wise max ignoring NAs (which represent "No")
      max_val <- do.call(pmax, c(mat, list(na.rm = TRUE)))
      
      # 3. Return "No" if all columns were "No" (or NA), otherwise the max value as character
      if_else(is.na(max_val), "No", as.character(max_val))
    }, 
    
    TPS_ADR = {
      mat <- across(
        starts_with(c("TPS_ADR")),
        ~ suppressWarnings(as.numeric(as.character(.x)))
      )
      
      max_val <- do.call(pmax, c(mat, list(na.rm = TRUE)))
      
      if_else(is.na(max_val), "No", as.character(max_val))
    }, 
    
    TPS_NLE = {
      mat <- across(
        starts_with(c("TPS_NLE")),
        ~ suppressWarnings(as.numeric(as.character(.x)))
      )
      
      max_val <- do.call(pmax, c(mat, list(na.rm = TRUE)))
      
      if_else(is.na(max_val), "No", as.character(max_val))
    }, 
    
    PSY_ADD_AU = {
      mat <- across(
        starts_with(c("PSY_ADD_ALC", "PSY_ADD_CNB", "PSY_ADD_AUT")),
        ~ suppressWarnings(as.numeric(as.character(.x)))
      )
      
      max_val <- do.call(pmax, c(mat, list(na.rm = TRUE)))
      
      if_else(is.na(max_val), "No", as.character(max_val))
    }, 
    
    PSY_PSC_BIP = {
      mat <- across(
        starts_with(c("PSY_PSC_IND", "PSY_TNH_BIP")),
        ~ suppressWarnings(as.numeric(as.character(.x)))
      )
      
      max_val <- do.call(pmax, c(mat, list(na.rm = TRUE)))
      
      if_else(is.na(max_val), "No", as.character(max_val))
    }, 
    
    PSY_DEP_NEV = {
      mat <- across(
        starts_with(c("PSY_TNH_NEV", "PSY_TNH_DEP")),
        ~ suppressWarnings(as.numeric(as.character(.x)))
      )
      
      max_val <- do.call(pmax, c(mat, list(na.rm = TRUE)))
      
      if_else(is.na(max_val), "No", as.character(max_val))
    }, 
    
    PSY_AU = {
      mat <- across(
        starts_with(c("PSY_AUT_IND", "PSY_DME_IND", "PSY_ENF_IND")),
        ~ suppressWarnings(as.numeric(as.character(.x)))
      )
      
      max_val <- do.call(pmax, c(mat, list(na.rm = TRUE)))
      
      if_else(is.na(max_val), "No", as.character(max_val))
    }, 
  )


merged_checks_recode <- merged_checks_recode %>%
  mutate(
    across(
      starts_with(c("TPS_","PSY_", "Prev_Psy_Adm")),
      ~ if_else(
        .x == "No",
        "No",
        as.character(year(DT_FIRST_AD) - as.numeric(.x))
      )
    )
  )  

#filter out BEN_RES_DPT="991" 
id_overseas <- merged_checks_recode %>%
  filter(BEN_RES_DPT=="991") %>%
  pull(ben_idt_ano) %>% unique
merged_checks_recode <- merged_checks_recode %>%
  filter(!ben_idt_ano %in% id_overseas)

#recode First Prescriber, and remove NA in First_prescriber (4 occurences DPN_QLF issue: No First prescriber as start is not 0 on the db)
merged_checks_recode <- merged_checks_recode %>%
  filter(!is.na(PSP_SPE_COD)) %>%
  filter(ben_idt_ano!="BaEzwe9hQqkmM_szW" & ben_idt_ano!="Bd67Qb6OEoog06oQw") %>%
  
  mutate(First_Prescriber = case_when(PSP_SPE_COD %in% c(1,22,23) ~ "GP",
                                      PSP_SPE_COD %in% c(17,33,75) ~ "Psych",
                                      TRUE ~ "Other"))

#Recode empty character cells as NA
merged_checks_recode <- merged_checks_recode %>%
  mutate(across(where(is.character), ~ na_if(trimws(.), "")))


# Find BEN_IDT_ANO where age is < 18 or > 39
excluded_ids <- merged_checks_recode %>%
  group_by(ben_idt_ano) %>%
  ungroup() %>%
  filter(BEN_AMA_COD < 18 | BEN_AMA_COD > 40) %>%
  pull(ben_idt_ano)

age_merged_checks_recode <- merged_checks_recode %>%
  rename(BEN_IDT_ANO=ben_idt_ano) %>%
  filter(BEN_IDT_ANO %in% excluded_ids)

#rmv these individuals and create categorical age
merged_checks_recode <- merged_checks_recode %>%
  rename(BEN_IDT_ANO=ben_idt_ano) %>%
  
  filter(!BEN_IDT_ANO %in% excluded_ids) %>%
  # Recode age into categories
  mutate(BEN_AMA_COD_cat = case_when(
    BEN_AMA_COD >= 18 & BEN_AMA_COD < 25 ~ "18-24",
    BEN_AMA_COD >= 25 & BEN_AMA_COD < 30 ~ "25-29",
    BEN_AMA_COD >= 30 & BEN_AMA_COD < 35 ~ "30-34",
    BEN_AMA_COD >= 35 & BEN_AMA_COD <= 40 ~ "35-40",
    TRUE ~ NA_character_ # Assigns NA to any ages outside these specific ranges
  )) 

#rmv individuals with a previous psychiatric inpatient admission
merged_checks_recode <- merged_checks_recode %>%
  filter(RIP_0_Length==0 & RIP_2_Length==0)


if (clean) {
# Observations with Discordant BEN_AMA_COD 
ABerrant_BEN_AMA_COD <- merged_checks_recode  %>%
  group_by(BEN_IDT_ANO) %>%
  filter(BEN_AMA_COD < 18 | BEN_AMA_COD > 40) %>%
  arrange(BEN_IDT_ANO)


#look up individuals with neg time
inconsistent_ids <- merged_checks_recode %>%
  arrange(BEN_IDT_ANO) %>%
  group_by(BEN_IDT_ANO) %>%
  filter(calc_stop<0 | calc_stop > 370) %>%
  pull(BEN_IDT_ANO) %>%
  unique() 
summary(merged_checks_recode$calc_stop)

#look up individuals (BEN_IDT_ANO) that should be marked as censored or dead
#in merged_checks_recode
censored_or_dead_ids <- merged_checks_recode %>%
  filter(
    (!is.na(MAX_TRT_DTD) & (calc_stop + grace > as.numeric(MAX_TRT_DTD-DT_FIRST_AD))) |
      (!is.na(BEN_DCD_DTE) & (calc_stop  + grace > as.numeric(BEN_DCD_DTE-DT_FIRST_AD))) |
       calc_stop >= LM_end
  ) %>%
  select(BEN_IDT_ANO, calc_stop, DT_FIRST_AD, MAX_TRT_DTD,BEN_DCD_DTE)

# View just their IDs or the full rows
head(censored_or_dead_ids)

}

# make numeric categorical
numeric_to_categ_col <- c( "CumulAnx", "CumulOtherMeds",
                           "CumulGP","CumulNonMed", "CumulOtherMed", "CumulPsych",
                           "P20_POP", "Nb_GP","Nb_Psych")


# Automatically find all columns ending with "_before" and transform them
merged_checks_recode2 <- merged_checks_recode 
table(merged_checks_recode2$HAD_Length,useNA="always")


categorize_gamma_vars <- function(df, cols, probs = seq(0, 1, length.out = 5)) {
  
  for (col in cols) {
    # Extract the column data
    x <- df[[col]]
    
    # Compute explicit quantile thresholds
    cuts <- quantile(x, probs = probs, na.rm = TRUE)
    
    # Check for duplicate cutoffs (common with zero-inflated gamma variables)
    if (anyDuplicated(cuts) > 0) {
      message(sprintf("Note: Duplicate cutoffs found for '%s' due to ties/zeros. Using unique thresholds.", col))
      cuts <- unique(cuts)
    }
    
    # Automatically generate range-based labels from the cutoffs
    n_intervals <- length(cuts) - 1
    bin_labels <- character(n_intervals)
    
    for (i in 1:n_intervals) {
      lower <- cuts[i]
      upper <- cuts[i+1]
      
      # Format integers cleanly, or keep 1 decimal place for continuous metrics
      if (all(floor(cuts) == cuts, na.rm = TRUE)) {
        bin_labels[i] <- paste0(round(lower), "–", round(upper))
      } else {
        bin_labels[i] <- paste0(round(lower, 1), "–", round(upper, 1))
      }
    }
    
    # Create the new categorical column (e.g., length_of_stay_cat)
    new_col_name <- paste0(col, "_cat")
    
    df <- df %>%
      mutate(
        !!new_col_name := cut(
          !!sym(col), 
          breaks = cuts, 
          include.lowest = TRUE, 
          labels = bin_labels
        )
      )
    
    # Print out a clean mapping for your paper/supplement text
    cat(sprintf("\n--- Mapped Categories for %s ---\n", col))
    mapping_table <- data.frame(
      Interval = bin_labels,
      Lower_Bound = cuts[1:n_intervals],
      Upper_Bound = cuts[2:(n_intervals + 1)]
    )
    print(mapping_table)
  }
  
  return(df)
}
merged_checks_recode3 <- categorize_gamma_vars(merged_checks_recode2, numeric_to_categ_col,
                                        probs = seq(0, 1, length.out = 10)) 
#do not categorize, use numeric variables as is
merged_checks_recode3 <- merged_checks_recode2

# merged_find_gp ----

fn_merged_find_gp <- function(merged_find_gp, covar_set) {
  
  # Select only non-numeric variables
  non_numeric_df <- merged_find_gp %>%
    select(all_of(covar_set))
  
  # Loop through each non-numeric column to print counts and percentages
  for (col_name in names(non_numeric_df)) {
    cat("\n==============================\n")
    cat("Variable:", col_name, "\n")
    cat("==============================\n")
    
    # Calculate counts and proportions (percentages)
    counts <- table(non_numeric_df[[col_name]], useNA = "ifany")
    percentages <- prop.table(counts) * 100
    
    # Combine into a clean summary data frame
    summary_table <- data.frame(
      Level = names(counts),
      Count = as.numeric(counts),
      Percentage = round(as.numeric(percentages), 2)
    )
    
    print(summary_table, row.names = FALSE)
  }
  
}

#round 1
merged_find_gp <- merged_checks_recode3
glimpse(merged_find_gp)
covar_set <- c("First_Prescriber","PHA_ATC_LIB",
               
               #select(merged_find_gp,all_of(starts_with("Cumul"))) %>% colnames(),
               
               select(merged_find_gp,all_of(c(starts_with("PSY_"),starts_with("TPS_")))) %>% colnames(),
               
              "Pregnant", select(merged_find_gp,all_of(starts_with("Has"))) %>% colnames(),
              
               select(merged_find_gp,all_of(starts_with("Length_"))) %>% colnames(),
              
              "season_year", "region", "FDEP20_quint",
              
              select(merged_find_gp,all_of(ends_with("_cat"))) %>% colnames() #includes BEN_AMA_COD (age)
)
fn_merged_find_gp(merged_find_gp, covar_set)


#round 2
merged_find_gp2 <- merged_find_gp %>%
  group_by (BEN_IDT_ANO) %>%
  
  mutate(
          RIP_Length = if_else(
            row_number() == 1,
            # First row per patient: 1 if any equals 1, 0 if all equal 0
            as.integer(RIP_0_Length == 1 | RIP_2_Length == 1),
            # Second row onward: 1 if any >= 0, 0 if all < 0
            as.integer(RIP_0_Length >= 0 | RIP_2_Length >= 0)
          ),
         
         MCO_SSR_HAD_Length = if_else(
           row_number() == 1,
           # First row per patient: 1 if any equals 1, 0 if all equal 0
           as.integer(MCO_Length == 1 | SSR_Length == 1 | HAD_Length == 1),
           # Second row onward: 1 if any >= 0, 0 if all < 0
           as.integer(MCO_Length >= 0 | SSR_Length >= 0 | HAD_Length >= 0)
         )
         ) %>% ungroup() %>%
  
  mutate(
         HasATMPInvAAH=case_when((HasATMPInv=="Yes" |
                                      HasAAH=="Yes")  ~ "Yes",
                                   TRUE ~ "No")
         
         ) %>%
  mutate(
    across(
      starts_with(c("PSY_", "TPS_", "Prev_Psy")),
      ~ if_else(.x == "No", "No", "Yes", missing = "Yes")
    )
  ) %>%
  mutate(
    # 1. Create PSY_PSC_BIP_NLE
    PSY_PSC_BIP_NLE = case_when(
      # If either is "Yes" (handling NA safely), return "Yes"
      coalesce(TPS_NLE == "Yes", FALSE) | coalesce(PSY_PSC_BIP == "Yes", FALSE) ~ "Yes",
      # Otherwise return "No"
      TRUE ~ "No"
    ),
    
    PSY_DEP_NEV_ADR_SED = case_when(
      # If either is "Yes" (handling NA safely), return "Yes"
      coalesce(TPS_ADR == "Yes", FALSE) | coalesce(TPS_SED == "Yes", FALSE) | coalesce(PSY_DEP_NEV == "Yes", FALSE) ~ "Yes",
      # Otherwise return "No"
      TRUE ~ "No"
    ),
    
    # 2. Create PSY_ADD
    PSY_ADD = case_when(
      # If either is "Yes" (handling NA safely), return "Yes"
      # Note: Assuming typo in request "PSY_ASS_TAB" intended to be "PSY_ADD_TAB" based on previous context.
      # If it truly is PSY_ASS_TAB, change it back below.
      coalesce(PSY_ADD_TAB == "Yes", FALSE) | coalesce(PSY_ADD_AU == "Yes", FALSE) ~ "Yes",
      # Otherwise return "No"
      TRUE ~ "No"
    )
  )
merged_find_gp2$FDEP20_quint <- as.character(merged_find_gp2$FDEP20_quint)
glimpse(merged_find_gp2)
covar_set2 <- c("First_Prescriber", "PHA_ATC_LIB",
                
                "HasALDNonPsy", "HasALDPsy", "HasATMPInvAAH","HasC2S",
                
                #select(merged_find_gp,all_of(ends_with("_cat"))) %>% colnames(),
                
                "PSY_DEP_NEV_ADR_SED",
                "PSY_PSC_BIP_NLE",#"PSY_PSC_BIP"
                 # "TPS_NLE","TPS_ADR","TPS_SED",
                "PSY_ADD","PSY_AU", #"PSY_ADD_TAB","PSY_ADD_AU",
                "Prev_Psy_Adm",
                
               "MCO_SSR_HAD_Length", #"RIP_Length",
               
                "Pregnant", 
               "BEN_AMA_COD_cat",
                
                "season_year", "region", "FDEP20_quint")
fn_merged_find_gp(merged_find_gp2, covar_set2)


#plot var-outcome ----
categ_var <- c(covar_set2)
num_var <- c( 
              "CumulAnx", "CumulOtherMeds",
              "CumulPsych",   "CumulGP",  "CumulOtherMed",  "CumulNonMed",
              
             "P20_POP","Nb_GP", "Nb_Psych") #"BEN_AMA_COD",

if (clean) {

#too computationnally intensive
# for (v in num_var) {
#   p <- ggplot(merged_find_gp2, aes(x = .data[[v]], y = calc_stop)) +
#     geom_smooth(method = "lm", color = "blue", fill = "lightblue", se = F) + # LOESS curve + confidence band
#     labs(
#       y = "Calc_stop",
#       x = v
#     ) +
#     theme_minimal() +
#     theme(plot.title = element_text(face = "bold", hjust = 0.5))
#   
#   print(p)
# }

# 2. Column charts for categorical variables (X = event, fill = category)
for (v in categ_var) {
  p <- ggplot(merged_find_gp2, aes(x = .data[[v]], y = calc_stop)) +
    geom_boxplot(fill = "skyblue", outlier.alpha = 0.6) + # Fixed geom and arguments
    labs(
      y = "Calc_stop",
      x = v
    ) +
    theme_minimal() +
    theme(plot.title = element_text(face = "bold", hjust = 0.5))
  
  
  print(p)
}
}
 
# merged_gp ----
merged_gp <- merged_find_gp2 %>%
  select(BEN_IDT_ANO, BEN_RES_DPT, calc_stop, DT_FIRST_AD,
         BEN_DCD_DTE, MAX_TRT_DTD,
         all_of(categ_var),all_of(num_var), 
         unique_psy_meds, event)

colSums(is.na(merged_gp))

if (clean) {
# Loop through and print frequency tables including NA counts
for (col in c(categ_var)) {
  cat("\n==============================\n")
  cat("Percentage Table for:", col, "\n")
  cat("==============================\n")
  
  # Convert to percentage and round to 2 decimal places for readability
  pct_table <- prop.table(table(merged_gp[[col]], useNA = "always")) * 100
  print(round(pct_table, 2))
}

# Summary statistics for all numeric columns
numeric_summary <- merged_gp %>% 
  select(all_of(num_var)) %>% 
  summary()
print(numeric_summary)

# Generate histograms for each numeric column
for (col in num_var) {
  p <- ggplot(merged_gp, aes(x = .data[[col]])) +
    geom_histogram(bins = 30, fill = "#2c3e50", color = "white") +
    theme_minimal() +
    labs(
      title = paste("Histogram of", col), 
      x = col, 
      y = "Frequency"
    )
  
  print(p)
}
}

# merged_imputed ----
#impute missing Nb_GP, Nb_Psych, FDEP and P20
denb_summary <- read_sas("./rfcommun/denb_ps_commune_01jan2022.sas7bdat") %>%
  group_by(DEP) %>%
  dplyr::summarize(
    Nb_GP_imp = mean(if_else(SPE %in% c("01", "22", "23"), NB_PS, 0), na.rm = TRUE),
    Nb_Psych_imp = mean(if_else(SPE %in% c("17", "33", "75"), NB_PS, 0), na.rm = TRUE),
    .groups = "drop"
  )

get_mode <- function(v, na.rm = TRUE) {
  if (na.rm) {
    v <- na.omit(v)
  }
  if (length(v) == 0) return(NA)
  
  uniqv <- unique(v)
  uniqv[which.max(tabulate(match(v, uniqv)))]
}
defa_summary <- read_sas("./rfcommun/defa_uu2020.sas7bdat") %>%
  mutate(DEP = paste0("0", substr(CODGEO, 1, 2))) %>%
  group_by(DEP) %>%
  dplyr::summarize(
    FDEP20_quint_imp = get_mode(FDEP20_quint, na.rm = TRUE),
    P20_POP_imp = mean(P20_POP, na.rm = TRUE),
    .groups = "drop"
  ) %>%
  mutate(FDEP20_quint_imp=as.character(FDEP20_quint_imp))
merged_imputed <- merged_gp %>%
  # 1. Bring in the reference data based on department matching
  left_join(select(denb_summary, DEP, Nb_GP_imp, Nb_Psych_imp), by = c("BEN_RES_DPT" = "DEP")) %>%
  left_join(select(defa_summary, DEP, FDEP20_quint_imp, P20_POP_imp), by = c("BEN_RES_DPT" = "DEP")) %>%
  # 2. Impute missing Nb_GP using sum_group1 (or whichever group represents your GPs)
  mutate(
    Nb_GP = if_else(is.na(Nb_GP), Nb_GP_imp, Nb_GP),
    Nb_Psych = if_else(is.na(Nb_Psych), Nb_Psych_imp, Nb_Psych),
    FDEP20_quint = if_else(is.na(FDEP20_quint), FDEP20_quint_imp, FDEP20_quint),
    P20_POP = if_else(is.na(P20_POP), P20_POP_imp, P20_POP)
  ) %>%
  # 3. Clean up the extra columns brought in by the join
  select(-Nb_GP_imp, -Nb_Psych_imp, -FDEP20_quint_imp, -P20_POP_imp)
colSums(is.na(merged_imputed))

#merged_listwise ----
#do not select variables where at least one missing value
colSums(is.na(merged_gp))

merged_listwise <- merged_gp %>%
  select(-Nb_GP, -Nb_Psych, -FDEP20_quint, -P20_POP)
#or na.omit
merged_listwise <- merged_gp %>% # Drop rows where NAs exist in ANY column EXCEPT psy_meds and event
                             drop_na(-c(unique_psy_meds, event))



#prepare to anal ----
#B0bZiV-OlT5nZ1B1W B-SclApBAH_FqrFdh B---DV4-HNQn4kVPX B-4VvGqbGHgPv1USA

if (LM_end_anal=="_lastpu_") {
  
  collapsed_data <- merged_gp %>%
    # Pre-calculate date differences to avoid repeated calculations and potential issues
    # with date arithmetic inside mutate with different types.
    mutate(
      death_delay = as.numeric(BEN_DCD_DTE - DT_FIRST_AD),
      max_trt_delay = as.numeric(MAX_TRT_DTD - DT_FIRST_AD)
    ) %>%
    mutate(
      # 1- Initialize stop=calc_stop
      stop = calc_stop,
      
      # 2- if stop>=365, then stop=366.5
      stop = if_else(stop >= 365, 366.5, stop),
      
      # 3- if (stop + grace > death_delay) then event_num=0 and stop=death_delay
      # We evaluate this condition sequentially. The first one met will apply its RHS.
      event_num = case_when(
        (stop + grace > death_delay) ~ 0,
        # 4- if (stop + grace > max_trt_delay) then event_num=0 and stop=max_trt_delay
        (stop + grace > max_trt_delay) ~ 0,
        # 5- if stop > LM_end, then event_num=0
        (stop > LM_end) ~ 0,
        # 6- all other situation, event_num=1
        TRUE ~ 1
      ),
      
      # Update stop based on conditions 3 and 4.
      # If condition 5 or 6 is met (and not 3 or 4), stop remains as set in step 2.
      stop = case_when(
        (stop + grace > death_delay) & (stop <= LM_end) ~ death_delay,
        (stop + grace > max_trt_delay) & (stop <= LM_end) ~ max_trt_delay,
        TRUE ~ stop
      )
    ) #%>%   select(-death_delay, -max_trt_delay)
  
  # Check the result
summary(collapsed_data$stop); hist(collapsed_data$stop); 
table(collapsed_data$event_num)

hist(collapsed_data %>% filter(event_num==1) %>% pull(stop))
hist(collapsed_data %>% filter(event_num==0) %>% pull(stop))
summary(collapsed_data %>% filter(event_num==0) %>% pull(stop))
tmp <- collapsed_data %>% filter(event_num==0)

} else if (LM_end_anal=="_lastsri_") {
  
  collapsed_data <- merged_gp %>%
    # Pre-calculate date differences to avoid repeated calculations and potential issues
    # with date arithmetic inside mutate with different types.
    mutate(
      death_delay = as.numeric(BEN_DCD_DTE - DT_FIRST_AD),
      max_trt_delay = as.numeric(MAX_TRT_DTD - DT_FIRST_AD)
    ) %>%
    mutate(
      # 1- Initialize stop=calc_stop
      stop = calc_stop,
      
      # 2- if stop>=365, then stop=366.5
      stop = if_else(stop >= 365, 366.5, stop),
      
      # 3- if (stop + grace > death_delay) then event_num=0 and stop=death_delay
      # We evaluate this condition sequentially. The first one met will apply its RHS.
      event_num = case_when(
        (stop + grace > death_delay) ~ 0,
        # 4- if (stop + grace > max_trt_delay) then event_num=0 and stop=max_trt_delay
        (stop + grace > max_trt_delay) ~ 0,
        # 5- if stop > LM_end, then event_num=0
        (stop > LM_end) ~ 0,
        event=="ATD_" ~ 2,
        event=="SWI_" ~ 3,
        
        # 6- all other situation, event_num=1
        TRUE ~ 1
      ),
      
      # Update stop based on conditions 3 and 4.
      # If condition 5 or 6 is met (and not 3 or 4), stop remains as set in step 2.
      stop = case_when(
        (stop + grace > death_delay) & (stop <= LM_end) & !event %in% c("SWI_", "ATD_") ~ death_delay,
        (stop + grace > max_trt_delay) & (stop <= LM_end) & !event %in% c("SWI_", "ATD_")  ~ max_trt_delay,
        TRUE ~ stop
      )
    ) #%>%   select(-death_delay, -max_trt_delay)
  
  # Check the result
  summary(collapsed_data$stop); hist(collapsed_data$stop); 
  table(collapsed_data$event_num)
  
  hist(collapsed_data %>% filter(event_num==1) %>% pull(stop))
  hist(collapsed_data %>% filter(event_num==2) %>% pull(stop));   summary(collapsed_data %>% filter(event_num==2) %>% pull(stop))
  hist(collapsed_data %>% filter(event_num==3) %>% pull(stop))
  
  hist(collapsed_data %>% filter(event_num==0) %>% pull(stop))
  summary(collapsed_data %>% filter(event_num==0) %>% pull(stop))
  tmp <- collapsed_data %>% filter(event_num==2)
  
} else if (LM_end_anal=="_lastatd_") {
  
  
  collapsed_data <- merged_gp %>%
    # Pre-calculate date differences to avoid repeated calculations and potential issues
    # with date arithmetic inside mutate with different types.
    mutate(
      death_delay = as.numeric(BEN_DCD_DTE - DT_FIRST_AD),
      max_trt_delay = as.numeric(MAX_TRT_DTD - DT_FIRST_AD)
    ) %>%
    mutate(
      # 1- Initialize stop=calc_stop
      stop = calc_stop,
      
      # 2- if stop>=365, then stop=366.5
      stop = if_else(stop >= 365, 366.5, stop),
      
      # 3- if (stop + grace > death_delay) then event_num=0 and stop=death_delay
      # We evaluate this condition sequentially. The first one met will apply its RHS.
      event_num = case_when(
        (stop + grace > death_delay) ~ 0,
        # 4- if (stop + grace > max_trt_delay) then event_num=0 and stop=max_trt_delay
        (stop + grace > max_trt_delay) ~ 0,
        # 5- if stop > LM_end, then event_num=0
        (stop > LM_end) ~ 0,
        event=="SWI_" ~ 2,
        
        # 6- all other situation, event_num=1
        TRUE ~ 1
      ),
      
      # Update stop based on conditions 3 and 4.
      # If condition 5 or 6 is met (and not 3 or 4), stop remains as set in step 2.
      stop = case_when(
        (stop + grace > death_delay) & (stop <= LM_end) & !event %in% c("SWI_") ~ death_delay,
        (stop + grace > max_trt_delay) & (stop <= LM_end) & !event %in% c("SWI_")  ~ max_trt_delay,
        TRUE ~ stop
      )
    ) #%>%   select(-death_delay, -max_trt_delay)
  
  # Check the result
  summary(collapsed_data$stop); hist(collapsed_data$stop); 
  table(collapsed_data$event_num)
  
  hist(collapsed_data %>% filter(event_num==1) %>% pull(stop))
  hist(collapsed_data %>% filter(event_num==2) %>% pull(stop));   summary(collapsed_data %>% filter(event_num==2) %>% pull(stop))

  hist(collapsed_data %>% filter(event_num==0) %>% pull(stop))
  summary(collapsed_data %>% filter(event_num==0) %>% pull(stop))
  tmp <- collapsed_data %>% filter(event_num==2)
}
save(collapsed_data, file=paste0("./sasdata1/collapsed_data", LM_end_anal, grace, ".RData"))
