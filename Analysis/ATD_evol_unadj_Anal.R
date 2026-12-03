#hdr ----
rm(list=ls())

library(haven)
library(data.table)
library(dplyr)
library(lubridate)
library(stringr)
library(purrr)
library(ggplot2)
library(survival)
library(ranger)
library(prodlim)
library(caret)
library(ipw)

ML<-FALSE
first_trials <- FALSE
LM_start <- 0
LM_end <- 365
grace <- 45
LM_end_anal <- "_lastpu_" #"_lastpu_" "_lastatd_" "_lastsri_" 
CR_anal <-"_survival";# "_survival" "_cr"

load(file=paste0("./sasdata1/collapsed_data", LM_end_anal, grace, ".RData")) 
collapsed_data <- collapsed_data %>% drop_na(c(Nb_GP, Nb_Psych, P20_POP, FDEP20_quint))


if (CR_anal=="_survival") {
#no CR anal
collapsed_data <- collapsed_data %>%
  mutate(event_num=case_when(
    event_num==0 | event_num==4 ~ 0,
    TRUE ~ 1
  ))
} else if (CR_anal=="_cr") {
  collapsed_data <- collapsed_data %>%
    mutate(event_num=case_when(
      event_num==0 | event_num==4 ~ 0,
      TRUE ~ as.numeric(event_num)
    ))
}



#recode all Nos with zeros
collapsed_data <- collapsed_data %>%
  mutate(
    across(
      where(~ is.character(.x) || is.factor(.x)),
      ~ if_else(as.character(.x) == "No", "0", as.character(.x))
    )
  )

bsl_cat_set <- c("First_Prescriber",  #"PHA_ATC_LIB", 
                 
                 "HasALDNonPsy", "HasALDPsy", "HasATMPInvAAH","HasC2S",
     
     select(collapsed_data,all_of(ends_with("_cat",ignore.case = FALSE))) %>% colnames(),
     
     select(collapsed_data,all_of(starts_with(c("TPS_","PSY_","Prev_Psy_Adm"),ignore.case = FALSE))) %>% colnames(),

     select(collapsed_data,all_of(ends_with("_Length",ignore.case = FALSE))) %>% colnames(),
     
     "Pregnant", 
      
     "season_year", "region", "FDEP20_quint"
     )


bsl_num_set <- c( 
  "CumulAnx", "CumulOtherMeds", "CumulGP", "CumulPsych", "CumulOtherMed", "CumulNonMed", 
  
  "P20_POP","Nb_GP", "Nb_Psych"
) 

all_covar <- c(bsl_cat_set, bsl_num_set#, td_cat_set, td_num_set
)

formula_models  <<- as.formula(paste0("outcome ~ ", paste0(all_covar, collapse = " + ")))

formula_surv_models  <<- as.formula(paste0("Surv(stop, event_num) ~ ", paste0(all_covar, collapse = " + ")))


#Persistence/Incidence ----
library(survminer)
library(tidycmprsk)
library(ggsurvfit)

KM_data <- collapsed_data
KM_data$start <- LM_start


## Persistence/RMST (event free for CR)----
if (CR_anal=="_survival") {# "_survival" "_cr"

KM_data <- KM_data %>% mutate (event_num = ifelse(event_num==0, 0, 1)); table(KM_data$event_num)
KM_fit <- survfit(Surv(stop, event_num) ~ 1, data=KM_data )
print(KM_fit, rmean=LM_end)
summary(KM_fit, times=c(0, 30, 60, 90, 180, 365), se.fit=TRUE); #prob of survival

KM_fit_A <- survfit(Surv(stop, event_num) ~ First_Prescriber, data=KM_data)
print(KM_fit_A, rmean=LM_end) #RMST
summary(KM_fit_A, times=c(0, 30, 60, 90, 180, 365), se.fit=TRUE); #prob of survival
save(KM_fit_A, file=paste0("./sasdata1/KM_fit", LM_end_anal,grace, ".RData"))

## curves
# Define your exact colors 
if (LM_end_anal=="_lastpu_") {
  ylab <- "Remaining on psychotropic"
} else if (LM_end_anal=="_lastatd_") {
  ylab <- "Remaining on ATD"
} else if (LM_end_anal=="_lastsri_") {
  ylab <- "Remaining on SSRI"
}
p <- ggsurvplot(
  KM_fit_A,
  ###
  fun = NULL, #"event" : plots 1 - S(t) (cumulative incidence of discontinuation)
  ###
  data = KM_data,
  conf.int = F,
  xlab = "Time since SSRI initiation (days)",
  ylab = ylab, #"Probability of remaining on treatment", "Cumulative probability of discontinuation"
  title = element_blank()
)
p
p <- p$plot +
  # coord_cartesian(ylim = c(0.85, 1.00)) +
  # scale_y_continuous(
  #   breaks = seq(0.85, 1.00, by = 0.05),
  #   limits = c(0.85, 1.00)
  # )+
  scale_x_continuous(
    breaks = seq(0, 365, by = 60)
    #limits = c(0, 365) # Optional: uncomment to force a specific end limit
    ) +
  scale_color_manual(
    labels = c(
      "First_Prescriber=GP"       = "GP",
      "First_Prescriber=Other"   = "Other",
      "First_Prescriber=Psych"       = "Psych."
    ), 
    values=c(
      "First_Prescriber=GP"       = "blue",
      "First_Prescriber=Other"   = "green",
      "First_Prescriber=Psych"       = "red"
    )
  ) +
  guides(fill = "none",
         color = guide_legend(
           override.aes = list(size = 3.5)  # thickness of legend lines
         )) + 
  theme(
    legend.position = "inside",
    legend.position.inside = c(0.20, 0.80),   
    legend.background = element_rect(fill = "white", color = "white"),
    legend.title = element_blank(),    
    legend.key.width = unit(1.5, "cm"),
    legend.key = element_blank(), 
    legend.text=element_text(size = 12)
  )
p
ggexport(p,filename = paste0("./sasdata1/KM_curves", LM_end_anal,grace, ".png"))


# Incidence/RMTL - Not used
# times_eval <- c(0, 30, 60, 90, 180, 365)
# 
# # Overall cohort
# s_overall <- summary(KM_fit, times = times_eval, se.fit = TRUE)
# inc_overall <- data.frame(
#   time      = s_overall$time,
#   n.risk    = s_overall$n.risk,
#   n.event   = s_overall$n.event,
#   cum_inc   = 1 - s_overall$surv,
#   std.err   = s_overall$std.err,
#   ci_lower  = pmax(0, (1 - s_overall$surv) - 1.96 * s_overall$std.err),
#   ci_upper  = pmin(1, (1 - s_overall$surv) + 1.96 * s_overall$std.err)
# )
# print(inc_overall)
# 
# # Stratified by First_Prescriber
# s_grp <- summary(KM_fit_A, times = times_eval, se.fit = TRUE)
# inc_grp <- data.frame(
#   strata    = s_grp$strata,
#   time      = s_grp$time,
#   n.risk    = s_grp$n.risk,
#   n.event   = s_grp$n.event,
#   cum_inc   = 1 - s_grp$surv,
#   std.err   = s_grp$std.err,
#   ci_lower  = pmax(0, (1 - s_grp$surv) - 1.96 * s_grp$std.err),
#   ci_upper  = pmin(1, (1 - s_grp$surv) + 1.96 * s_grp$std.err)
# )
# print(inc_grp)
# 
# # Overall RMTL up to LM_end
# tbl_overall <- summary(KM_fit, rmean = LM_end, print.rmean = TRUE)$table
# rmtl_overall <- LM_end - tbl_overall
# c(rmst = tbl_overall, rmtl = rmtl_overall)
# 
# # Stratified RMTL by First_Prescriber up to LM_end
# tbl_grp <- summary(KM_fit_A, rmean = 180, print.rmean = TRUE)$table
# res_grp <- data.frame(
#   strata = rownames(tbl_grp),
#   rmst   = tbl_grp[, "rmean"],
#   rmtl   = LM_end - tbl_grp[, "rmean"],
#   se     = tbl_grp[, "se(rmean)"]
# )
# print(res_grp, row.names = FALSE)


## Incidence/RTML ----
} else if (CR_anal == "_cr") {
  if (LM_end_anal=="_lastatd_") {
    KM_data$event_factor <- factor(
      KM_data$event_num,
      levels = c(0, 1, 2),
      labels = c("Censored", "ATD discontinuation", "Other class initiation")
    )
  } else {
    
  KM_data$event_factor <- factor(
    KM_data$event_num,
    levels = c(0, 1, 2,3),
    labels = c("Censored", "SSRI discontinuation", "Other ATD initiation", "Other Class initiation")
  )
  }

  
times <- c(0, 30, 60, 90, 180, 365)
cif_fit <- tidycmprsk::cuminc(
    Surv(stop, event_factor) ~ 1, 
    data=KM_data
  )
est_times <- tidy(cif_fit, times = times, conf.int = TRUE)
print(est_times)


cif_fit_A <- tidycmprsk::cuminc(
  Surv(stop, event_factor) ~ First_Prescriber, 
  data=KM_data
)
save(cif_fit_A, file=paste0("./sasdata1/cif_fit", LM_end_anal,grace, ".RData"))
est_times_A <- tidy(cif_fit_A, times = times, conf.int = TRUE)
print(est_times_A)

#RMTL
tau <- 365
grid_times <- seq(0, tau, by = 1)

cif_grid <- tidy(cif_fit, times = grid_times, conf.int = FALSE)

# Compute cause-specific RMTL up to tau for each outcome and First_Prescriber stratum
rmtl_cr_summary <- do.call(
  rbind,
  lapply(split(cif_grid, list(cif_grid$outcome), drop = TRUE), function(d) {
    d <- d[order(d$time), ]
    rmtl_val <- sum(diff(d$time) * d$estimate[-nrow(d)])
    data.frame(
      outcome = d$outcome[1],
      tau     = tau,
      rmtl    = rmtl_val,
      row.names = NULL
    )
  })
)
print(rmtl_cr_summary, row.names = FALSE)

# Ditto by prescriber specialty
 cif_grid <- tidy(cif_fit_A, times = grid_times, conf.int = FALSE)
 grp_col  <- intersect(c("strata", "group"), names(cif_grid))[1]
 
 rmtl_tidy <- do.call(
   rbind,
   lapply(split(cif_grid, list(cif_grid$outcome, cif_grid[[grp_col]]), drop = TRUE), function(d) {
     d <- d[order(d$time), ]
     data.frame(
       outcome = d$outcome[1],
       group   = d[[grp_col]][1],
       tau     = tau,
       rmtl    = sum(diff(d$time) * d$estimate[-nrow(d)]),
       row.names = NULL
     )
   })
 )
 print(rmtl_tidy, row.names = FALSE)
 
 
### curves ----
 generate_dynamic_cr_reports <- function(cif_obj=cif_fit_A, time_breaks = seq(0, 365, by = 60)) {
   
   # --- 1. Extract Event Names dynamically ---
   # The 'tidycmprsk' object stores the levels of the event factor.
   # We assume the reference/first level is always "Censored" (event_num 0).
   
   # Get all levels present in the object
   all_levels <- levels(cif_obj$data$event_factor)
   
   # Remove "Censored" to get only the competing risks events
   event_outcomes <- all_levels[all_levels != "Censored"]
   
   message(paste("Generating graphs for:", paste(event_outcomes, collapse = ", ")))
   
   # --- 2. Create a function to generate a SINGLE plot based on an outcome name ---
   # This is essentially your function, slightly adjusted for robustness
   make_plot <- function(outcome_name) {
     
     cif_obj |>
       ggcuminc(outcome = outcome_name, linewidth = 1) +
       scale_ggsurvfit(x_scales = list(breaks = time_breaks)) +
       
       # --- NEW: Format Y axis to remove % sign ---
       # We use labels = scales::number_format(accuracy = 0.1) 
       # to show numbers like 0.0, 0.2, 0.4
       scale_y_continuous(
         labels = scales::number_format(accuracy = 0.01),
         expand = c(0, 0) # Starts exactly at 0
       ) +
       
       # --- Corrected Manual Scales ---
       scale_color_manual(
         values = c("GP" = "blue", "Other" = "green", "Psych" = "red"),
         labels = c("GP" = "GP", "Other" = "Other", "Psych" = "Psych.")
       ) +
       scale_fill_manual(
         values = c("GP" = "blue", "Other" = "green", "Psych" = "red"),
         labels = c("GP" = "GP", "Other" = "Other", "Psych" = "Psych.")
       ) +
       
       # --- Labels & Theme ---
       labs(
         x = "Time since SSRI initiation (days)",
         y = paste(outcome_name),
         color = NULL,
         fill = NULL
       ) +
       
       guides(
         fill = "none",
         color = guide_legend(override.aes = list(size = 3.5))
       ) +
       theme(
         # Legend Position
         legend.position = "inside",
         legend.position.inside = c(0.15, 0.80),
         
         # Legend Appearance
         legend.background = element_rect(fill = "white", color = "white"),
         legend.key = element_blank(),
         legend.text = element_text(size = 12),
         
         # --- Ensures Open Box & Clean Look ---
         panel.background = element_blank(),
         # Keep axis lines
         axis.line = element_line(color = "black"),
         # Remove grid
         panel.grid = element_blank(),
         # Ensure no border box
         panel.border = element_blank(),
         
         # Adjust the titles (the labels describing the axis)
         axis.title = element_text(size = 14),
         
         # Adjust the tick labels (the numbers along the axis)
         axis.text = element_text(size = 12)
       )
   }
   
   # --- 3. Loop (Map) over the event names ---
   # We use purrr::map to apply make_plot to every event found in step 1.
   plot_list <- map(event_outcomes, make_plot)
   
   # Optional: Name the list elements so you can access them by name later
   names(plot_list) <- event_outcomes
   
   # --- 4. Return arranged plots (using patchwork) ---
   # wrap_plots takes a list of ggplot objects and combines them.
   # If plot_list has 2 items, it makes 1 row, 2 columns.
   # If plot_list has 3 items, it makes 1 row, 3 columns (adjust nrow/ncol if needed).
   
   return(plot_list)
 }
 
 # Assuming your fit object is named cif_fit_A
 # produced based on the factor levels: c("Censored", "Discontinuation", "Other Class")
 
 # === SCENARIO A: The analysis with 3 labels ===
 # Output: A combined plot with 3 panels automatically.
 report_cr_plots <- generate_dynamic_cr_reports(cif_fit_A)
 print(report_cr_plots)
 for (plot_name in names(report_cr_plots)) {
   
   # 1. Get the current plot object
   current_plot <- report_cr_plots[[plot_name]]
   
   # 2. Construct the unique filename
   # Sanitize plot_name just in case it has spaces or special characters
   safe_name <- gsub("[ /()]", "_", plot_name)
   ggexport(current_plot,filename = paste0("./sasdata1/Incid_curves", LM_end_anal,grace,"_" ,safe_name,".png"))
 }
}


## event-free RMST ----

library(tidycmprsk)

tau <- 365
grid_times <- seq(0, tau, by = 1)

# Helper: compute RMTL for every "<group> <cause>" curve in cif_fit_A$cmprsk
rmtl_from_fit <- function(fit, times_grid) {
  cm <- fit$cmprsk
  curve_names <- setdiff(names(cm), "Tests")
  
  out <- lapply(curve_names, function(nm) {
    obj <- cm[[nm]]
    parts <- strsplit(nm, " (?=[^ ]+$)", perl = TRUE)[[1]]
    grp   <- parts[1]
    cause <- parts[2]
    
    idx <- findInterval(times_grid, obj$time)
    cif_at_t <- ifelse(idx == 0, 0, obj$est[pmin(idx, length(obj$est))])
    rmtl_val <- sum(diff(times_grid) * cif_at_t[-length(cif_at_t)])
    
    data.frame(
      group = grp,
      cause = cause,
      rmtl  = rmtl_val,
      stringsAsFactors = FALSE
    )
  })
  do.call(rbind, out)
}

# Sum RMTL across all competing causes per group, then subtract from tau
rmtl_tbl <- rmtl_from_fit(cif_fit_A, grid_times)

rmst_event_free <- do.call(
  rbind,
  lapply(split(rmtl_tbl, rmtl_tbl$group), function(d) {
    total_lost <- sum(d$rmtl)
    data.frame(
      group           = d$group[1],
      tau             = tau,
      rmtl_all_causes = total_lost,
      rmst_event_free = tau - total_lost,
      row.names       = NULL
    )
  })
)

print(rmst_event_free, row.names = FALSE)


# NOT USED
# ##patchwork the curves ----
# load(file=paste0("./sasdata1/cif_fit_lastpu_45.RData")); #KM_fit_A
# load(file=paste0("./sasdata1/cif_fit_lastatd_45.RData")); cif_fit_cr1_A <- cif_fit_A
# load(file=paste0("./sasdata1/cif_fit_lastsri_45.RData")); cif_fit_cr2_A <- cif_fit_A
# 
# 
# 
# library(patchwork)
# 
# prescriber_cols <- c(
#   "GP"    = "#0072B2",
#   "Psych" = "#D55E00",
#   "Other" = "#009E73"
# )
# 
# prescriber_labs <- c(
#   "GP"    = "GP",
#   "Psych" = "Psych",
#   "Other" = "Other"
# )
# 
# # 1. Extract 1 - KM from survfit object KM_fit_A
# df_1mkm <- data.frame(
#   time        = KM_fit_A$time,
#   one_minus_s = 1 - KM_fit_A$surv,
#   strata      = rep(names(KM_fit_A$strata), KM_fit_A$strata)
# ) %>%
#   mutate(First_Prescriber = sub("^First_Prescriber=", "", strata))
# 
# # 2. Extract cumulative incidence from tidycmprsk::cuminc objects
# # Note: in tidy(cuminc_obj), `strata` holds the covariate level (e.g., "GP", "Psych", "Other")
# # and `outcome` holds the competing event labels.
# df_cr1 <- tidy(cif_fit_cr1_A) %>%
#   mutate(First_Prescriber = sub("^First_Prescriber=", "", as.character(strata)))
# 
# df_cr2 <- tidy(cif_fit_cr2_A) %>%
#   mutate(First_Prescriber = sub("^First_Prescriber=", "", as.character(strata)))
# 
# theme_epi <- theme(
#   # --- Background and Guides (Removing them) ---
#   panel.background = element_blank(),   # Remove main panel background
#   plot.background = element_blank(),    # Remove outer plot background
#   panel.grid = element_blank(),         # Remove ALL grid lines
#   panel.border = element_blank(),       # Remove border around the panel
#   
#   # --- Axis Formatting (Keeping them visible) ---
#   axis.line = element_line(color = "black", size = 1), # Set axis line color and thickness
#   axis.ticks = element_line(color = "black", size = 1), # Ensure ticks match axis lines
#   axis.text = element_text(color = "black", size = 12),   # Ensure text is black and readable
#   axis.title = element_text(color = "black", size = 14), # Ensure titles are bold and black
#   
#   legend.position = "inside",
#   legend.position.inside = c(0.50, 0.50),   
#   legend.background = element_rect(fill = "white", color = "white"),
#   legend.title = element_blank(),    
#   legend.key.width = unit(1.5, "cm"),
#   legend.key = element_blank(), 
#   strip.background = element_blank(),
#   legend.text=element_text(size = 12)
# )
# 
# # 3. Build panels A, B, and C
# p_a <- ggplot(df_1mkm, aes(x = time, y = one_minus_s, color = First_Prescriber)) +
#   geom_step(linewidth = 0.8) +
#   scale_color_manual(values = prescriber_cols, labels = prescriber_labs) +
#   scale_y_continuous(limits = c(0, 1), expand = c(0.01, 0.01)) +
#   scale_x_continuous(limits = c(0, 365), breaks = c(0,30,60,90,180, 365)) +
#   
#   labs(
#     title = "A",
#     x = "Time since SSRI initiation (days)",
#     y = "Cumulative probability of discontinuation (1 − KM)"
#   ) + 
#   theme_epi
# p_a
# ggexport(p_a,filename = "./sasdata1/KM-1_curves.png")
# 
# 
# p_b <- ggplot(df_cr1, aes(x = time, y = estimate, color = First_Prescriber, linetype = outcome)) +
#   geom_step(linewidth = 0.8) +
#   scale_color_manual(values = prescriber_cols, labels = prescriber_labs) +
#   scale_y_continuous(limits = c(0, 1), expand = c(0.01, 0.01)) +
#   scale_x_continuous(limits = c(0, 365), breaks = c(0,30,60,90,180, 365)) +
#   labs(
#     title = "B",
#     x = "Time since SSRI initiation (days)",
#     y = "Cumulative incidence"
#   ) +
#   theme_epi +
#   guides(linetype = guide_legend(title = NULL))
# 
# p_c <- ggplot(df_cr2, aes(x = time, y = estimate, color = First_Prescriber, linetype = outcome)) +
#   geom_step(linewidth = 0.8) +
#   scale_color_manual(values = prescriber_cols, labels = prescriber_labs) +
#   scale_y_continuous(limits = c(0, 1), expand = c(0.01, 0.01)) +
#   scale_x_continuous(limits = c(0, 365), breaks = c(0,30,60,90,180, 365)) +
#   labs(
#     title = "C",
#     x = "Time since SSRI initiation (days)",
#     y = "Cumulative incidence"
#   ) +
#   theme_epi +
#   guides(linetype = guide_legend(title = NULL))
# 
# # 4. Assemble 3-panel figure
# fig_2panel <- p_b+p_c
# fig_2panel
