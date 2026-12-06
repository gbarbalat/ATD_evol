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


LM_start <- 0
LM_end <- 365
grace <- 45
do_cox <- T
do_POGEE <- F



#Cox ----

fn_find_HR <- function(LM_end_anal, grace, CR_anal) {
  
  load(file=paste0("./sasdata1/full_data", LM_end_anal, grace, ".RData")) 
  
  #IPW ----
  MRow_data <- MRow_data %>%
    group_by(BEN_IDT_ANO) %>%
    filter(!any(is.na(Nb_GP) | 
                  is.na(Nb_Psych) | 
                  is.na(P20_POP) | 
                  is.na(FDEP20_quint))) %>%
    ungroup()
  #as factor exposure
  MRow_data$First_Prescriber <- factor(MRow_data$First_Prescriber, levels = c("GP", "Other", "Psych"))
  
  temp <- ipwtm(
    exposure = First_Prescriber,
    family = "multinomial",
    numerator = ~ 1,
    denominator = ~ HasALDNonPsy + HasALDPsy + HasATMPInvAAH + 
      HasC2S + BEN_AMA_COD_cat + PSY_DEP_NEV_ADR_SED + PSY_PSC_BIP_NLE + 
      PSY_ADD + PSY_AU + Prev_Psy_Adm + MCO_SSR_HAD_Length + RIP_Length + 
      Pregnant + season_year + region + FDEP20_quint + CumulAnx + 
      CumulOtherMeds + CumulGP + CumulPsych + CumulOtherMed + CumulNonMed + 
      P20_POP + Nb_GP + Nb_Psych,
    id = BEN_IDT_ANO,
    timevar     = stop,
    type        = "first",## only "first" is implemented for multinomial in ipwtm()
    data = as.data.frame(MRow_data),
    trunc = 0.01
  )
  summary(temp$ipw.weights)
  summary(temp$weights.trunc)
  hist(temp$weights.trunc)
  
  
  MRow_data <- MRow_data %>%
    group_by(BEN_IDT_ANO) %>%
    filter(!any(is.na(Nb_GP) | 
                  is.na(Nb_Psych) | 
                  is.na(P20_POP) | 
                  is.na(FDEP20_quint))) %>%
    ungroup()
  MRow_data$w <- temp$weights.trunc
  
  if (CR_anal=="_survival") {
    #no CR anal
    MRow_data <- MRow_data %>%
      mutate(event_num=case_when(
        event_num==0 | event_num==4 ~ 0,
        TRUE ~ 1
      ))
  } else if (CR_anal=="_cr") {
    MRow_data <- MRow_data %>%
      mutate(event_num=case_when(
        event_num==0 | event_num==4 ~ 0,
        TRUE ~ as.numeric(event_num)
      ))
  }
  
  
  
  #recode all Nos with zeros
  MRow_data <- MRow_data %>%
    mutate(
      across(
        where(~ is.character(.x) || is.factor(.x)),
        ~ if_else(as.character(.x) == "No", "0", as.character(.x))
      )
    )
  
  bsl_cat_set <- c("First_Prescriber",  #"PHA_ATC_LIB", 
                   
                   "HasALDNonPsy", "HasALDPsy", "HasATMPInvAAH","HasC2S",
                   
                   select(MRow_data,all_of(ends_with("_cat",ignore.case = FALSE))) %>% colnames(),
                   
                   select(MRow_data,all_of(starts_with(c("TPS_","PSY_","Prev_Psy_Adm"),ignore.case = FALSE))) %>% colnames(),
                   
                   select(MRow_data,all_of(ends_with("_Length",ignore.case = FALSE))) %>% colnames(),
                   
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
                   #id=BEN_IDT_ANO, #necessary if more than one event type
                   robust=T,
                   cluster=BEN_IDT_ANO,
                   weights = MRow_data$w,
                   data = MRow_data 
  )
  
  summary_fit <- summary(cox_fit)
  PHA <- NULL
  #PHA <- cox.zph(cox_fit)
  
  return(list(summary_fit=summary_fit, 
              PHA=PHA))
  
}#end of fn to calculate HR and verify PHA


# lastpu_surv <- fn_find_HR(LM_end_anal = "_lastpu_", grace = 45, CR_anal = "_survival")
# save(lastpu_surv, file="./sasdata1/All_Cox_45_Mult_lastpu.RData")

lastatd_surv <- fn_find_HR(LM_end_anal = "_lastatd_", grace = 45, CR_anal = "_survival")
save(lastatd_surv, file="./sasdata1/All_Cox_45_Mult_lastatd.RData")

lastsri_surv <- fn_find_HR(LM_end_anal = "_lastsri_", grace = 45, CR_anal = "_survival")
save(lastsri_surv, file="./sasdata1/All_Cox_45_Mult_lastsri.RData")
