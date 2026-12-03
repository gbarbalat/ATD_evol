rm(list=ls())

library(dplyr)
library(gtsummary)
library(lubridate)

grace <- 45
LM_start <- 0 
LM_end <- 365
LM_end_anal <- "_lastpu_" #"_lastpu_" "_lastatd_" "_lastsri_" 
load(file=paste0("./sasdata1/full_data", LM_end_anal, grace, ".RData")) #MRow_data

# flowchart ----
library(DiagrammeR)

# Create the flowchart using Graphviz DOT language
flowchart_code <- "
digraph cohort_flowchart {
  
  # Graph setup for top-to-bottom layout
  rankdir=TB;
  node [shape = box, style = 'rounded,filled', fillcolor = '#F8F9FA', color = '#2C3E50', fontname = 'Helvetica', fontsize = 12, margin = 0.3];
  edge [fontname = 'Helvetica', fontsize = 10, color = '#2C3E50'];

  # Define Nodes
  box1 [label = 'Women 18-39 with SSRI\\n2022-2023', fillcolor = '#EBF5FB'];
  
  box2 [label = 'Women 18-39 with first SSRI\\n2022-2023', fillcolor = '#EBF5FB'];
  
  # Invisible intermediate port on the vertical line for the horizontal arrow to branch from
  mid_point [shape = point, width = 0, height = 0, label = ''];

  exclusion [label = '- Psychotropic medication within the year,\\n- Antiepileptics, antipsychotics, lithium\\n  within the first 30 days after SSRI initiation', 
             shape = box, style = 'rounded,filled', fillcolor = '#FDEDEC', color = '#E74C3C', fontname = 'Helvetica', fontsize = 11];

  # Define Strict Vertical Flow
  box1 -> mid_point [arrowhead = none, weight = 10];
  mid_point -> box2 [weight = 10];
  
  # Horizontal Red Exclusion Arrow branching from the vertical path
  edge [style = solid, color = '#E74C3C', constraint = false];
  mid_point -> exclusion [label = ''];

  # Force exact horizontal alignment between the midpoint on the arrow and the exclusion box
  { rank = same; mid_point; exclusion; }
}
"

# Render the flowchart
grViz(flowchart_code)


# SUmmarize MRow ----

# Helper function to calculate the mode (handles NAs)
get_mode <- function(x) {
  if (all(is.na(x))) return(NA) # Handle all NA cases
  ux <- unique(na.omit(x))
  if (length(ux) == 0) return(NA) # Handle cases where all are NA after omit
  ux[which.max(tabulate(match(x, ux)))]
}

# Pre-list of variables for specific summaries
# Variables for First only (as requested)
first_vars <- c("season_year", "BEN_AMA_COD_cat", "Prev_Psy_Adm") 

# Variables for First AND Average (Numeric)
avg_vars <- c("Nb_GP", "Nb_Psych", "P20_POP")

# Variables for First AND Average (Numeric, identified by prefix)
cumul_prefix <- "Cumul"

# Variables for First AND Mode (Non-Numeric/Categorical)
mode_vars <- c("region", "FDEP20_quint", "Pregnant", "MCO_SSR_HAD_Length", 
               "RIP_Length", "First_Prescriber", "HasALDNonPsy", "HasALDPsy", 
               "HasATMPInvAAH", "HasC2S")

# Variables for PSY_ prefix (Case sensitive - handled by selection helper below)
psy_prefix <- "PSY_" 

summarize_data <- function(df) {
patient_data <- df %>%
  # Select relevant columns. Exclude IDs and time-varying columns that don't fit the aggregation logic.
  # Keep BEN_IDT_ANO for grouping.
  select(BEN_IDT_ANO, start, stop, event_num, event,
         all_of(first_vars),
         all_of(avg_vars),
         starts_with(cumul_prefix),
         all_of(mode_vars),
         starts_with(psy_prefix, ignore.case = FALSE)) %>% # Case sensitive PSY_ prefix
  
  group_by(BEN_IDT_ANO) %>%
  
   summarise(
    # --- 1. Variables to take First ---
    # season_year, BEN_AMA_COD_cat, variables starting with Psy_Adm, 
    # and variables starting with PSY_ (case sensitive)
    across(c(all_of(first_vars), starts_with(psy_prefix, ignore.case = FALSE)), 
           ~first(.x, order_by = start, na_rm = TRUE), # Ensures 'first' is chronological
           .names = "First_{col}"),
    
    # --- 2. Cumul variables & specified numerics: First AND Average ---
    # across() combines these into a single list for efficient processing
    across(c(starts_with(cumul_prefix), all_of(avg_vars)),
           list(
             First = ~first(.x, order_by = start, na_rm = TRUE),
             Mean = ~mean(.x, na.rm = TRUE)
           ),
           .names = "{col}_{fn}" # Names will be e.g., "CumulAnx_First", "CumulAnx_Mean"
    ),
    
    # --- 3. Specified Categoricals: First AND Mode ---
    across(all_of(mode_vars),
           list(
             First = ~first(.x, order_by = start, na_rm = TRUE),
             Mode = ~get_mode(.x)
           ),
           .names = "{col}_{fn}" # Names e.g., "region_First", "region_Mode"
    ),
    
    # --- 4. delay between start and stop ---
    # A. Delay SPECIFIC to this event_num block
    Event_Group_Start = min(start, na.rm = TRUE),
    Event_Group_Stop  = max(stop, na.rm = TRUE),
    Event_Group_Delay = max(stop, na.rm = TRUE) - min(start, na.rm = TRUE),
    
    # B. OVERALL Patient First Start (Across all event_nums)
    # We find the minimum start date within this group, 
    # and assume that's the patient's absolute minimum.
    # (Valid because data is partitioned, and we take minimum of mins).
    Pat_First_Start_Abs = min(start, na.rm = TRUE),
    
    # C. OVERALL Patient Last Stop (Across all event_nums)
    Pat_Last_Stop_Abs = max(stop, na.rm = TRUE),
    
    
    # --- 5. Last event_num and last event ---
    # Assumes data is ordered chronologically.
    Last_Event_Num = last(event_num, order_by = start),
    #Last_Event = last(event, order_by = start),
    
    .groups = "drop"
  ) %>%

  mutate(
    Overall_Pat_Delay = Pat_Last_Stop_Abs - Pat_First_Start_Abs
  )
  
# Check the result
 glimpse(patient_data)
 
 return(patient_data)
}
patient_data <- summarize_data(MRow_data)


# Table 1 ----
# 2. Create the gtsummary Table 1
table1 <- patient_data %>%
  # Select columns to display in the table. Exclude the ID.
  select(-BEN_IDT_ANO) %>%
  tbl_summary(
    by = First_Prescriber_First, # Define the exposure variable used for columns
    
    # # Customize labels for better presentation
    # label = list(
    #   Mean_Delay ~ "Mean Time to Event (days)", # Adjust based on your interpretation
    #   Last_Event_Num ~ "Event Status at End of Follow-up",
    #   Mode_Pregnant ~ "Pregnancy Status (Mode)",
    #   Mode_MCO_SSR_HAD_Length ~ "Care Facility Length (Mode)",
    #   Mode_RIP_Length ~ "Care Facility Length (Mode)",
    #   
    #   # Add labels for Mean_Cumul_* variables here if desired,
    #   # or let gtsummary use the clean names derived in summarise()
    # ),
    
    # Define how to display different types of variables
    statistic = list(
      # For continuous variables, show Mean (SD)
      all_continuous() ~ "{mean} ({sd})",
      #all_continuous() ~ "{median} ({p25}, {p75})",
      
      # For categorical variables (Mode columns and Last_Event_Num), show n (%)
      c(all_categorical(), Last_Event_Num) ~ "{n} ({p}%)"
    ),
    
    # Ensure event_num is treated as categorical for display
    type = list(Last_Event_Num = "categorical"),
    
    # Handle missing data
    missing_text = "Missing"
  ) %>%
  # Add overall column summarizing all participants regardless of exposure
  add_overall(last = TRUE) %>% # Set to TRUE to place Overall column on the right
  
  # Add p-values comparing the groups defined by First_Prescriber
  # Appropriate tests (t-test, ANOVA, Chi-square, Fisher's) are chosen automatically based on data distribution
  add_p(
    # Optional: Specify particular tests for specific variables if needed
    # test = list(Age ~ "t.test")
  ) %>%
  # Bold variable names
  bold_labels() %>%
  # Set table caption
  modify_caption("**Table 1. Patient Baseline Characteristics**")

# Print the table
table1


#compare full/listwise ----
library(rstatix)     # for cohen_d
library(DescTools)   # for CramerV
MRow_data_LW <- MRow_data  %>% group_by(BEN_IDT_ANO) %>%
  # Check across specified columns if any row in the group has NA
  # Note: We select columns using a minus-c (-) approach inside across()
  filter(!any(if_any(-c(psy_meds, event, calc_stop), is.na))) %>%
  ungroup()
patient_data_listwise <- summarize_data(df=MRow_data_LW)

make_table1 <- function(merged_ignore, merged_ignore_full) {
  
  if (!is.null(merged_ignore$BEN_IDT_ANO)) merged_ignore$BEN_IDT_ANO <- NULL
  
  vars <- intersect(names(merged_ignore), names(merged_ignore_full))
  res_list <- list()
  
  for (v in vars) {
    is_imp <- is.na(merged_ignore[[v]])
    v_obs  <- merged_ignore[[v]]#[!is_imp]
    v_imp  <- merged_ignore_full[[v]]#[is_imp]
    
    if (is.numeric(merged_ignore_full[[v]])) {
      # ---- continuous
      test <- tryCatch(t.test(v_obs, v_imp), error = function(e) NULL)
      smd <- tryCatch({
        df <- data.frame(val = c(v_obs, v_imp),
                         grp = rep(c("obs","imp"), c(length(v_obs), length(v_imp))))
        cohens_d(val ~ grp, data = df)$effsize
      }, error = function(e) NA_real_)
      
      row <- tibble(
        Variable = v,
        Level = "",
        Obs = if (length(v_obs)>0) sprintf("%.2f (%.2f)", mean(v_obs, na.rm=TRUE), sd(v_obs, na.rm=TRUE)) else NA,
        Imp = if (length(v_imp)>0) sprintf("%.2f (%.2f)", mean(v_imp, na.rm=TRUE), sd(v_imp, na.rm=TRUE)) else NA,
        p_value = if (!is.null(test)) signif(test$p.value, 3) else NA,
        Effect = round(smd, 3)
      );
      
      # row <- tibble(
      #   Variable = v,
      #   Level = "",
      #   # Calculate Median, Q1 (25th), and Q3 (75th) percentiles for Observed data
      #   Obs = if (length(v_obs) > 0) {
      #     # Ensure NAs are removed before calculation
      #     stats_obs <- quantile(v_obs, probs = c(0.5, 0.25, 0.75), na.rm = TRUE)
      #     sprintf("%.2f (%.2f, %.2f)", stats_obs[1], stats_obs[2], stats_obs[3])
      #   } else NA,
      #   
      #   # Calculate Median, Q1 (25th), and Q3 (75th) percentiles for Imputed data
      #   Imp = if (length(v_imp) > 0) {
      #     stats_imp <- quantile(v_imp, probs = c(0.5, 0.25, 0.75), na.rm = TRUE)
      #     sprintf("%.2f (%.2f, %.2f)", stats_imp[1], stats_imp[2], stats_imp[3])
      #   } else NA,
      #   
      #   p_value = if (!is.null(test)) signif(test$p.value, 3) else NA,
      #   Effect = round(smd, 3)
      # )
      
      res_list[[v]] <- row
      
    } else {
      # ---- categorical
      v_obs <- factor(v_obs)
      v_imp <- factor(v_imp, levels = levels(v_obs))
      tbl <- table(c(v_obs, v_imp), rep(c("obs","imp"), c(length(v_obs), length(v_imp))))
      chi <- tryCatch(suppressWarnings(chisq.test(tbl)), error = function(e) NULL)
      crv <- tryCatch(CramerV(tbl, bias.correct=TRUE), error = function(e) NA_real_)
      
      # main row (variable name, with p + cramer)
      main_row <- tibble(
        Variable = v,
        Level = "",
        Obs = "",
        Imp = "",
        p_value = if (!is.null(chi)) signif(chi$p.value, 3) else NA,
        Effect = round(crv, 3)
      )
      
      # rows per level
      levs <- union(levels(v_obs), levels(v_imp))
      obs_tab <- table(v_obs)
      imp_tab <- table(v_imp)
      lev_rows <- tibble(
        Variable = "",
        Level = levs,
        Obs = paste0(obs_tab[levs], " (", round(100*prop.table(obs_tab)[levs],1), "%)"),
        Imp = paste0(imp_tab[levs], " (", round(100*prop.table(imp_tab)[levs],1), "%)"),
        p_value = NA,
        Effect = NA
      )
      
      res_list[[v]] <- bind_rows(main_row, lev_rows)
    }
  }
  
  bind_rows(res_list)
}

patient_data <- patient_data %>%
  mutate(
    # Convert columns starting with 'RIP' or 'MCO' to character
    # We list them individually to be explicit
    across(starts_with("RIP"), as.character),
    across(starts_with("MCO"), as.character),
    
    # Convert specific column Last_Event_Num to character
    Last_Event_Num = as.character(Last_Event_Num)
  )
patient_data_listwise <- patient_data_listwise %>%
  mutate(
    # Convert columns starting with 'RIP' or 'MCO' to character
    # We list them individually to be explicit
    across(starts_with("RIP"), as.character),
    across(starts_with("MCO"), as.character),
    
    # Convert specific column Last_Event_Num to character
    Last_Event_Num = as.character(Last_Event_Num)
  )
table1_compare <- make_table1(patient_data, patient_data_listwise)
print(table1_compare, n=Inf)


#save ----
save(table1,table1_compare,file=paste0("./sasdata1/Charact_Mult", LM_end_anal, grace, ".RData"))
