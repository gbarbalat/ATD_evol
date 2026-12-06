/* can't do this on R as files are too heavy ...*/ 
%let grace = 45;
%let LM_start = 0;
%let LM_end = 365;


/* =========================================================================
   Step 1: Clean dates where MAX_TRT_DTD or BEN_DCD_DTE precede DT_FIRST_AD
   ========================================================================= */
data work.merged_checks_recode;
    set sasdata1.merged_&grace;
    format MAX_TRT_DTD BEN_DCD_DTE DT_FIRST_AD yymmdd10.;
    
    if MAX_TRT_DTD < DT_FIRST_AD then MAX_TRT_DTD = today();
    if BEN_DCD_DTE < DT_FIRST_AD then BEN_DCD_DTE = today();
run;

/* Sort data by patient and start time to prepare for sequential operations */
proc sort data=work.merged_checks_recode;
    by BEN_IDT_ANO start;
run;

/* =========================================================================
   Step 2: Update last row's next_exe_date and stop per patient
   ========================================================================= */
data work.merged_checks_recode2;
    set work.merged_checks_recode;
    by BEN_IDT_ANO start;
    
    /* Calculate grace_adm for each row based on hospital/admission lengths */
    /* Using max() safely handles cases where multiple length columns are > 0 */
    length_hosp = max(
        coalesce(MCO_Length, 0), 
        coalesce(SSR_Length, 0), 
       /* coalesce(HAD_Length, 0), */
        coalesce(RIP_0_Length, 0)
    );
    
    if length_hosp > 0 then 
		grace_adm = min(&grace + length_hosp, stop - start);    
	else 
        grace_adm = &grace;

    /* Existing logic for the last row per patient */
    if last.BEN_IDT_ANO then do;
        /* Correct SAS syntax for finding the minimum across columns */
        next_exe_date = min(BEN_DCD_DTE, MAX_TRT_DTD, DT_FIRST_AD + 365);
        stop = next_exe_date - DT_FIRST_AD;
    end;
run;

/* =========================================================================
   Step 3: Db for Bsl analysis
   ========================================================================= */
/* Sort chronologically to evaluate the sequential stop condition per patient */
proc sort data=work.merged_checks_recode2;
    by ben_idt_ano start;
run;

data work.merged_checks_recode3;
    set work.merged_checks_recode2;
    by ben_idt_ano start;
    
    retain stop_found;
    if first.ben_idt_ano then stop_found = 0;
    
    /* Sequential evaluation for stop */
    if stop_found = 0 then do;
        keep_row = 1;

        /* stop at first switch */
        if (stop - start) > grace_adm then do; 
            calc_stop = start; 
            stop_found = 1;
			keep_row = 0;
			call missing(psy_meds, event);
        end;
		else if event = 'ATD_' or event = 'SWI_' then do;
			calc_stop = stop;
			stop_found = 1;
		end; 
        else if last.ben_idt_ano then do;
            calc_stop = stop;
            stop_found = 1;
			keep_row = 0;
        end;
    end;
    else keep_row = 0;
run;




data work.merged_checks_recode4;
    /* The keep= option tells SAS which variables to write to the output */
    /* AND defines the order they appear in the dataset. */
    set work.merged_checks_recode3 (keep=
        ben_idt_ano 
        start 
        PSP_SPE_COD 
        stop 
        calc_stop 
        event 
        psy_meds
		stop_found
    );

    /* Since the variables are already defined by the SET statement, */
    /* RETAIN is only necessary here if you are performing calculations */
    /* that need to carry values across rows (e.g., a counter or sum). */
    /* If you just want them ordered, RETAIN is not strictly required here. */
run;

proc sort data=work.merged_checks_recode4;
    by ben_idt_ano start; /* Replace start_date with your chronological variable */
run;

data work.merged_checks_recode5;
    set work.merged_checks_recode4;
    by ben_idt_ano;

    /* Track the number of rows elapsed since the first stop_found = 1 */
    /* 0 = stop_found=1 has not happened yet */
    /* 1 = current row is the first stop_found=1 */
    /* 2 = current row is the immediate next row (N+1) */
    retain rows_since_stop 0;

    if first.ben_idt_ano then rows_since_stop = 0;

    /* Trigger counter on the first stop_found = 1, or increment if already triggered */
    if rows_since_stop > 0 then rows_since_stop + 1;
    else if stop_found = 1 then rows_since_stop = 1;

    /* Output all rows prior to stop (0), the stop row itself (1), and the N+1 row (2) */
    if rows_since_stop <= 2 then output;

    drop rows_since_stop;
run;


/* Step 1: Sort descending within each patient so the "next" row comes immediately BEFORE */
proc sort data=work.merged_checks_recode5 out=work.rev_sorted;
    by BEN_IDT_ANO descending START;
run;

/* Step 2: Grab the next row's PSP_SPE_COD using LAG, then restore chronological order */
data work.with_next;
    set work.rev_sorted;
    by BEN_IDT_ANO;

    /* LAG in reverse order = LEAD (next row) in forward order */
    PSP_next = lag(PSP_SPE_COD);
    if first.BEN_IDT_ANO then call missing(PSP_next);
run;

proc sort data=work.with_next out=work.sorted_data;
    by BEN_IDT_ANO START;
run;

/* Step 3: Extract first ATD_ (excluding patients with prior SWI_) */
data sasdata1.chgto_ATD (keep=BEN_IDT_ANO PSP_cur PSP_next FIRST_ATD_DATE psy_meds);
    set work.sorted_data;
    by BEN_IDT_ANO;

    retain flag_found_first_atd 0
           flag_swi_before 0;

    if first.BEN_IDT_ANO then do;
        flag_found_first_atd = 0;
        flag_swi_before = 0;
    end;

    if event = "SWI_" and flag_found_first_atd = 0 then flag_swi_before = 1;

    if flag_found_first_atd = 1 or flag_swi_before = 1 then delete;

    if event = "ATD_" and flag_found_first_atd = 0 then do;
        flag_found_first_atd = 1;
        FIRST_ATD_DATE = STOP;
        PSP_cur = PSP_SPE_COD;
        output;
    end;
run;

data sasdata1.chgto_SWI (keep=BEN_IDT_ANO PSP_cur PSP_next FIRST_SWI_DATE psy_meds);
    set work.sorted_data;
    by BEN_IDT_ANO;

    retain flag_found_first_swi 0
           flag_atd_before 0;

    if first.BEN_IDT_ANO then do;
        flag_found_first_swi = 0;
        flag_atd_before = 0;
    end;

    /* Block patient if ATD_ occurs before any SWI_ */
    if event = "ATD_" and flag_found_first_swi = 0 then flag_atd_before = 1;

    if flag_found_first_swi = 1 or flag_atd_before = 1 then delete;

    if event = "SWI_" and flag_found_first_swi = 0 then do;
        flag_found_first_swi = 1;
        FIRST_SWI_DATE = STOP;
        PSP_cur = PSP_SPE_COD;
        output;
    end;
run;
