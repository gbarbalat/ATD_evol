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
library(tidyr)

ML<-FALSE
first_trials <- FALSE
LM_start <- 0
LM_end <- 365
grace <- 45
do_cox <- T
do_POGEE <- F

POGEE_IA <- FALSE
Rx_anal <- FALSE
save_plots <- FALSE



#IPW ----
load(file=paste0("./sasdata1/collapsed_data_lastpu_45.RData")) 
collapsed_data <- collapsed_data %>% drop_na(c(Nb_GP, Nb_Psych, P20_POP, FDEP20_quint))

temp <- ipwpoint(
  exposure = First_Prescriber,
  family = "multinomial",
  numerator = ~ 1,
  denominator = ~ HasALDNonPsy + HasALDPsy + HasATMPInvAAH + 
    HasC2S + BEN_AMA_COD_cat + PSY_DEP_NEV_ADR_SED + PSY_PSC_BIP_NLE + 
    PSY_ADD + PSY_AU + Prev_Psy_Adm + MCO_SSR_HAD_Length + 
    Pregnant + season_year + region + FDEP20_quint + CumulAnx + 
    CumulOtherMeds + CumulGP + CumulPsych + CumulOtherMed + CumulNonMed + 
    P20_POP + Nb_GP + Nb_Psych,
  data = as.data.frame(collapsed_data),
  trunc = 0.01
)
summary(temp$ipw.weights)
summary(temp$weights.trunc)
hist(temp$weights.trunc)


# POGEE ----
if (do_POGEE) {
pseudo <- function(data, CR_anal, var="event_num", cause, weights = NULL) { 
  
  dt <-10 #computational issues if dt <- 1
  tau <- max(collapsed_data$stop) #LM_end
  times <- seq(0, tau, by = dt)  # discretized times up to restriction time tau
  time <- collapsed_data$stop; 
  status <- data %>% select(var) %>% pull
  table(status, useNA="always")
  f <- prodlim(Hist(time, status)~1, data=data)
  
  if (CR_anal=="_survival") { #is event-free RMST in cr anal
    pv <- jackknife(f, times = times, cause = cause)  # pseudo-values matrix: subjects x times
    head(pv) %>% print
    outcome <- apply(pv, 1, function(s) {
      sum(diff(times) * (head(s, -1) + tail(s, -1)) / 2)
    })
    
  } else if (CR_anal=="_cr") { #RMTL for one competing event
    pv <- jackknife(f, times = times, cause = cause)  # pseudo-values matrix: subjects x times
    head(pv) %>% print
    outcome <- apply(pv, 1, function(s) {
      sum(diff(times) * (head(s, -1) + tail(s, -1)) / 2)
    }) 
  }
  
  hist(outcome)
  return(outcome)
  
}

fn_get_estimates <- function(LM_end_anal, CR_anal, cause) {
  
load(file=paste0("./sasdata1/collapsed_data", LM_end_anal, grace, ".RData")) 
collapsed_data <- collapsed_data %>% drop_na(c(Nb_GP, Nb_Psych, P20_POP, FDEP20_quint))
collapsed_data$w <- temp$weights.trunc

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

if (Rx_anal) {
  
  #make PHA_ATC_LIB char as factor and ref=SERTRALINE
  collapsed_data <- collapsed_data %>%
    mutate(PHA_ATC_LIB = forcats::fct_relevel(as.factor(PHA_ATC_LIB), "SERTRALINE"))
  #add "PHA_ATC_LIB" to bsl_cat 
  all_covar <- c(all_covar, "PHA_ATC_LIB")
  
  formula_surv_models <- Surv(stop, event_num) ~ HasALDNonPsy + HasALDPsy + HasATMPInvAAH + 
    HasC2S + BEN_AMA_COD_cat + PSY_DEP_NEV_ADR_SED + PSY_PSC_BIP_NLE + 
    PSY_ADD + PSY_AU + Prev_Psy_Adm + MCO_SSR_HAD_Length + 
    Pregnant + season_year + region + FDEP20_quint + CumulAnx + 
    CumulOtherMeds + CumulGP + CumulPsych + CumulOtherMed + CumulNonMed + 
    P20_POP + Nb_GP + Nb_Psych + First_Prescriber + PHA_ATC_LIB
  
  formula_models <- outcome ~ HasALDNonPsy + HasALDPsy + HasATMPInvAAH + 
    HasC2S + BEN_AMA_COD_cat + PSY_DEP_NEV_ADR_SED + PSY_PSC_BIP_NLE + 
    PSY_ADD + PSY_AU + Prev_Psy_Adm + MCO_SSR_HAD_Length + 
    Pregnant + season_year + region + FDEP20_quint + CumulAnx + 
    CumulOtherMeds + CumulGP + CumulPsych + CumulOtherMed + CumulNonMed + 
    P20_POP + Nb_GP + Nb_Psych + First_Prescriber + PHA_ATC_LIB
}

outcome <- pseudo(data=collapsed_data, 
                  CR_anal=CR_anal, 
                  var="event_num",
                  cause=cause)

POGEE_data <- collapsed_data %>% 
  mutate(id=1:nrow(collapsed_data),
         outcome = outcome
  )
summary(POGEE_data$outcome)


formula_IA <- as.formula(
  outcome ~ First_Prescriber + Prev_ALDNonPsy + Prev_ALDPsy + 
    Prev_ATMPInvAAH + Prev_C2S + BEN_AMA_COD_cat + CumulPrev_Anx_cat + 
    CumulPrev_Meds_cat + CumulPrev_SeenGP_cat + CumulPrev_SeenNonMed_cat + 
    CumulPrev_SeenOtherMed_cat + CumulPrev_SeenPsych_cat + P20_POP_cat + 
    Nb_GP_cat + Nb_Psych_cat + TPS_NLE + TPS_ADR + TPS_SED + 
    PSY_ADD_TAB + PSY_ADD_AU + PSY_PSC_BIP + PSY_DEP_NEV + PSY_AU + 
    Prev_Pregnant + Prev_Psy_Adm + season_year + region + FDEP20_quint +
    First_Prescriber : FDEP20_quint
)
gee_model <- geepack::geeglm(formula_models, #formula_IA formula_models
                             id=id,
                             weights = POGEE_data$w,#NULL,#POGEE_data$w
                             data = POGEE_data, 
                             corstr = "independence",
                             family = gaussian #Gamma(link = "log") gaussian
) 
sum_gee_model <- summary(gee_model)
estimate_Other <- sum_gee_model$coefficients["First_PrescriberOther","Estimate"]
estimate_se_Other <- sum_gee_model$coefficients["First_PrescriberOther","Std.err"]

estimate_Psych <- sum_gee_model$coefficients["First_PrescriberPsych","Estimate"]
estimate_se_Psych <- sum_gee_model$coefficients["First_PrescriberPsych","Std.err"]

return(list(estimate_Other=estimate_Other, estimate_se_Other=estimate_se_Other, 
            estimate_Psych=estimate_Psych, estimate_se_Psych=estimate_se_Psych))

}

list_RMST_lastpu <- fn_get_estimates(LM_end_anal = "_lastpu_", CR_anal = "_survival", cause=1)
list_RMST_lastatd <- fn_get_estimates(LM_end_anal = "_lastatd_", CR_anal = "_survival", cause=1)
list_RMST_lastsri <- fn_get_estimates(LM_end_anal = "_lastsri_", CR_anal = "_survival", cause=1)

list_RMTL_lastatd1 <- fn_get_estimates(LM_end_anal = "_lastatd_", CR_anal = "_cr", cause=1)
list_RMTL_lastatd2 <- fn_get_estimates(LM_end_anal = "_lastatd_", CR_anal = "_cr", cause=2)
list_RMTL_lastsri1 <- fn_get_estimates(LM_end_anal = "_lastsri_", CR_anal = "_cr", cause=1)
list_RMTL_lastsri2 <- fn_get_estimates(LM_end_anal = "_lastsri_", CR_anal = "_cr", cause=2)
list_RMTL_lastsri3 <- fn_get_estimates(LM_end_anal = "_lastsri_", CR_anal = "_cr", cause=3)

# LM_end_anal <- "_lastsri_" #"_lastpu_" "_lastatd_" "_lastsri_"
# CR_anal <-"_survival";# "_survival" "_cr"

# make plot ----
# Function to extract data from a list and calculate CIs
process_list <- function(input_list, analysis_name) {
  tibble(
    Analysis = analysis_name,
    # Use pivoting logic to extract Other/Psych into rows
    Prescripteur = c("Other", "Psych."),
    Beta = c(input_list$estimate_Other, input_list$estimate_Psych),
    SE = c(input_list$estimate_se_Other, input_list$estimate_se_Psych)
  )
}

# Combine all lists
plot_data_survival <- bind_rows(
  process_list(list_RMST_lastpu, "Any psychotropic*"),
  process_list(list_RMST_lastatd, "Any antidepressant"),
  process_list(list_RMST_lastsri, "Any SSRI")
) |>
  # Calculate 95% CIs
  mutate(
    Conf.low = Beta - (1.96 * SE),
    Conf.high = Beta + (1.96 * SE),
    # Ensure Analysis is a factor so it plots in the order we want
    Analysis = factor(Analysis, levels = c("Any psychotropic*", "Any antidepressant", "Any SSRI"))
  )

plot_data_cr <- bind_rows(
    process_list(list_RMTL_lastatd1, "CR analysis 1\nDiscont ATD"),
    process_list(list_RMTL_lastatd2, "CR analysis 1\nIntroduce other class"),
    process_list(list_RMTL_lastsri1, "CR analysis 2\nDiscont SSRI"),
    process_list(list_RMTL_lastsri2, "CR analysis 2\nIntroduce ATD"),
    process_list(list_RMTL_lastsri3, "CR analysis 2\nIntroduce other class")
    
  ) |>
    # Calculate 95% CIs
    mutate(
      Conf.low = Beta - (1.96 * SE),
      Conf.high = Beta + (1.96 * SE),
      # Ensure Analysis is a factor so it plots in the order we want
      Analysis = factor(Analysis, levels = c( "CR analysis 1\nDiscont ATD", "CR analysis 1\nIntroduce other class", 
                                              "CR analysis 2\nDiscont SSRI", "CR analysis 2\nIntroduce ATD", 
                                              "CR analysis 2\nIntroduce other class"))
    )

# Define your specific colors
pd_colors <- c("Other" = "green", "Psych." = "red")

fn_plot_estimtes <- function(plot_data, y_lab, x_lab) {
  
  # Define colors for reproducibility
  pd_colors <- c("Other" = "green", "Psych." = "red")
  
  ggplot(plot_data, aes(x = Analysis, y = Beta, color = Prescripteur)) +
    # 0. Reference line
    geom_hline(yintercept = 0, linetype = "dashed", color = "grey60") +
    
    # --- NEW APPROACH ---
    # 1. Draw the error bars first (no dot) using geom_linerange
    geom_linerange(aes(ymin = Conf.low, ymax = Conf.high),
                   size = 0.8, # Thickness of error bar line
                   position = position_dodge(width = 0.5)) +
    
    # 2. Draw the dots ON TOP as a separate layer using geom_point
    geom_point(aes(y = Beta),
               size = 2.5,   # Set actual small dot size here
               shape = 19,   # Solid circle
               position = position_dodge(width = 0.5),
               # Crucial: ensures dots are added to the legend
               show.legend = NA) +
  
  # 2. Scales
  scale_y_continuous(labels = scales::number_format(accuracy = 0.1)) +
    scale_color_manual(values = pd_colors) +
    
    # 3. Labels & Titles
    labs(
      x = x_lab,
      y = y_lab,
      color = NULL
    ) +
    
    # 4. Theme Configuration
    theme_classic() +
    theme(
      legend.position = c(0.85, 0.55),
      legend.background = element_rect(fill = "white", color = "white"),
      legend.title = element_blank(),
      legend.text = element_text(size = 12),
      axis.title = element_text(size = 14),
      axis.text = element_text(size = 12),
      panel.border = element_blank(),
      panel.grid = element_blank()
    )
}
plot_survival <- fn_plot_estimtes(plot_data_survival, "RMST difference (days)", "Endpoint definition (last dispensing)")
plot_cr <- fn_plot_estimtes(plot_data_cr, "RMTL difference (days)", "Event definition")
save(plot_cr, plot_survival, file=paste0("./sasdata1/plots_adj_anal_", grace,".RData"))

plot_survival@data
plot_cr@data

if (save_plots) {
  plot_cr_updated <- plot_cr +
    scale_x_discrete(name = "Event definition", 
                     labels=c("CR analysis 1\nDiscont ATD" = "Antidepressant\ndiscontinuation (CR 1)", 
                              "CR analysis 1\nIntroduce other class" = "Other psychotropic\nclass (CR 1)", 
                              "CR analysis 2\nDiscont SSRI" = "SSRI\ndiscontinuation (CR 2)",
                              "CR analysis 2\nIntroduce ATD"="Other\nantidepressant (CR 2)",
                              "CR analysis 2\nIntroduce other class"="Other psychotropic\nclass (CR 2)")) + 
    theme(legend.position = c(0.05, 0.95))
  
ggsave(plot=plot_survival_updated,
       width = 7.71, #7.71 for survival
       height = 4.89,
       filename = paste0("./Citrix_PARTAGE-108/BARBALAT/plot_Adj_persistence_", grace, ".png"))
ggsave(plot=plot_cr_updated,
       width = 12, #7.71 for survival
       height = 4.89,
       scale=1,
       filename = paste0("./Citrix_PARTAGE-108/BARBALAT/plot_Adj_event_", grace, ".png"))

ggsave(plot=plot_survival_updated,
       width = 7.71, #7.71 for survival
       height = 4.89,
       filename = paste0("./sasdata1/download/plot_Adj_persistence_", grace, ".png"))
ggsave(plot=plot_cr_updated,
       width = 12, #7.71 for survival
       height = 4.89,
       scale=1,
       filename = paste0("./sasdata1/download/plot_Adj_event_", grace, ".png"))
}
}

#Cox ----
if (do_cox) {

fn_find_HR <- function(LM_end_anal, grace, CR_anal) {
  load(file=paste0("./sasdata1/collapsed_data", LM_end_anal, grace, ".RData")) 
  collapsed_data <- collapsed_data %>% drop_na(c(Nb_GP, Nb_Psych, P20_POP, FDEP20_quint))
  collapsed_data$w <- temp$weights.trunc
  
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
  
  formula_surv_models  <<- as.formula(paste0("Surv(stop, event_num) ~ ", paste0(all_covar, collapse = " + ")))
  
    #multivar model
    cox_fit <- coxph(formula_surv_models , 
                     weights = w,
                     data = collapsed_data )
    
    summary_fit <- summary(cox_fit)
    PHA <- cox.zph(cox_fit)
    
    return(list(summary_fit=summary_fit, 
                PHA=PHA))
    
  }#end of fn to calculate HR and verify PHA


lastpu_surv <- fn_find_HR(LM_end_anal = "_lastpu_", grace = 45, CR_anal = "_survival")
lastatd_surv <- fn_find_HR(LM_end_anal = "_lastatd_", grace = 45, CR_anal = "_survival")
lastsri_surv <- fn_find_HR(LM_end_anal = "_lastsri_", grace = 45, CR_anal = "_survival")

save(lastpu_surv, lastatd_surv, lastsri_surv, file="./sasdata1/All_Cox_45.RData")

}#end of do_cox




#POGEE IA ----
if (POGEE_IA) {
  
  
  if (!"id" %in% names(collapsed_data)) {
    collapsed_data$id <- seq_len(nrow(collapsed_data))
  }
  
  # 2. Build the Event 1 (Discontinuation) subset
  df_cause1 <- collapsed_data %>%
    select(id, all_of(all_covar)) %>%
    mutate(
      cause = "Event1", 
      pseudo_val = outcome1
    )
  
  # 3. Build the Event 2 (Switching) subset
  df_cause2 <- collapsed_data %>%
    select(id, all_of(all_covar)) %>%
    mutate(
      cause = "Event2", 
      pseudo_val = outcome2
    )
  
  # 4. Stack them together into POGEE_data_IA
  POGEE_data_IA <- bind_rows(df_cause1, df_cause2) %>%
    mutate(
      cause = factor(cause, levels = c("Event1", "Event2")) # Set Event1 as baseline reference
    )
  
  # Quick check of your stacked structure (should have 2 * nrow(collapsed_data) rows)
  dim(POGEE_data_IA)
  head(POGEE_data_IA)
  
  
  formula_IA <- as.formula(
    paste("pseudo_val ~ cause + (", paste(all_covar, collapse = " + "), ") * cause")
  )
  
  gee_model <- geepack::geeglm(formula_IA  ,
                               id=id,
                               weights = NULL,#NULL,#sw,
                               data = POGEE_data_IA, 
                               corstr = "exchangeable",
                               family = gaussian #Gamma(link = "log") gaussian
  ) 
  summary(gee_model)
}


# PVML ----
if (ML) {
error    <- rep(0, length(bsl_set))
mtry_vec <- 1:(length(bsl_set))
folds <- createFolds(1:nrow(POGEE_data), k = 5, list = FALSE, returnTrain = FALSE)
#folds    <- chunk(1:nrow(collapsed_data), n.chunks = 5)
for(mtry in (mtry_vec)) {
  print(mtry)
  error_inner <- rep(0,5)
  for(k in 1:5) {
    
    d_train <- POGEE_data %>% select(all_of(all_covar), id, outcome) %>%
      slice(which(folds != k))
    
    d_test <- POGEE_data %>% select(all_of(all_covar), id, outcome) %>%
      slice(which(folds == k))
    
    rforest     <- ranger(formula = formula_models, data = d_train %>% na.omit, 
                          replace = FALSE, mtry = NULL) #, importance="permutation"
    rforest; #rforest$variable.importance#OOB performance
    preds       <- predict(rforest, data = d_test)$predictions
    error_inner[k] <- mean((d_test$outcome - preds)^2)
    R2(d_test$outcome , preds)
    
    #survival forest
    rforest_survival <- ranger(formula = formula_surv_models, data = cox_data %>% slice_sample(n=100000), 
                               replace = FALSE, mtry = NULL, importance="permutation")
    rforest_survival
    plot(rforest_survival$unique.death.times, rforest_survival$survival[1,])

    #glmnet
    train(formula = formula_models, data = d_train %>% na.omit, method="glmnet")
  }
  
  error[mtry] <- mean(error_inner)
  
}

mtry_opt <- mtry_vec[which.min(error)]

rforest           <- ranger(formula = formula_models, 
                            data = collapsed_data, #train, test, eval rather than total sample!!!!!
                            replace = FALSE, mtry = NULL)
RMST_rforest      <- predict(rforest, data = collapsed_data)$predictions


#pdp way too long 
#pdp::partial(rforest, pred.var = "Nb_Psych", prob = TRUE, which.class = "pos",plot = TRUE, rug = TRUE, train = d_train)
}


#PV-lmtp ----

