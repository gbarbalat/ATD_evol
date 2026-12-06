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
	
    if first.ben_idt_ano then do;
		/* Initialize retention flag */
		stop_found = 1; 
		
		/* Condition: If gap is too big immediately on Row 1 */
		if (stop - start) > grace_adm then do;
			/* Keep this row, but stop searching */
			keep_row = 1;
			/* Stop date is the start of this record */
			calc_stop = start;
			/* stop_found remains 1, ensuring all subsequent rows go to the 'else keep_row=0' block */
			call missing(event, psy_meds);
		end;
		else do;
			/* Gap is acceptable, keep row, but keep searching in subsequent rows */
			keep_row = 1;
			/* no calc_stop */
			stop_found = 0;
		end;
    end;
	
    /* Sequential evaluation for stop if NOT the first row AND still looking */
    else if stop_found = 0 then do;
        keep_row = 1;
        if (stop - start) > grace_adm then do;
            calc_stop = start; 
            stop_found = 1;
			keep_row = 0;
			call missing(event, psy_meds);
		end;		
        else if last.ben_idt_ano then do;
            calc_stop = stop;
            stop_found = 1;
			keep_row = 1;
        end;
    end;
	
    /* Catch-all for rows after stop_found = 1 */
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
    /* 1. Read the dataset */
    set work.merged_checks_recode4;
    by ben_idt_ano;

    /* 2. Initialize a temporary counter variable for each new patient ID */
    /* RETAIN ensures 'stop_count' isn't reset to missing automatically */
    retain stop_count 0;
    
    /* If it's the first row of a new patient, reset the count to 0 */
    if first.ben_idt_ano then stop_count = 0;

    /* 3. Determine if we should output this row based on previous rows */
    /* 
       We output the row if:
       A) stop_found is 0 (it hasn't happened yet)
       OR
       B) stop_found is 1 AND this is the first time we've seen it for this patient (stop_count == 0)
    */
    if stop_found = 0 or (stop_found = 1 and stop_count = 0) then do;
        output;
    end;

    /* 4. Update the counter if the current row triggered a stop */
    if stop_found = 1 then stop_count = stop_count + 1;
    
    /* 
       Crucial Note: Because of RETAIN, stop_count will now stay >= 1 
       for the rest of this patient's rows, meaning the condition in Step 3 
       will fail for all subsequent records, and they will not be output.
    */

    /* 5. Clean up the temporary counter variable so it's not in the final table */
    drop stop_count;
run;

/* 1. Sort the data to ensure it is chronological by patient */
/* NOTE: I've used 'START' in the PROC SORT based on your previous snippet */
proc sort data=work.merged_checks_recode5 out=work.sorted_data;
    by BEN_IDT_ANO START; 
run;

/* 2. Identify first ATD_ event and grab next row's specialty using POINT */
data sasdata1.chgto_ATD (keep=BEN_IDT_ANO PSP_cur PSP_next FIRST_ATD_DATE psy_meds);
    /* Read the sorted data normally to move observation by observation */
    set work.sorted_data nobs=total_obs;
    by BEN_IDT_ANO;

    /* --- NEW RETAIN FLAGS --- */
    /* flag_found_first_atd: Tracks if we have already processed the first ATD_ (stops processing for ID) */
    /* flag_swi_before: Tracks if a SWI_ event was encountered BEFORE the first ATD_ */
    retain flag_found_first_atd 0
           flag_swi_before 0;

    /* Reset flags at the start of each new patient ID */
    if first.BEN_IDT_ANO then do;
        flag_found_first_atd = 0;
        flag_swi_before = 0;
    end;

    /* --- NEW LOGIC: Detect SWI_ event BEFORE processing ATD_ logic --- */
    /* If the current row is SWI_ and we haven't found an ATD_ yet */
    if event = "SWI_" and flag_found_first_atd = 0 then do;
        flag_swi_before = 1; /* Set the block flag */
    end;
    /* ------------------------------------------------------------ */


    /* --- UPDATED EXECUTION LOGIC --- */

    /* A) If we have already found the first ATD_, or IF A SWI_ OCCURRED FIRST: */
    /* We skip processing entirely for this observation. */
    if flag_found_first_atd = 1 or flag_swi_before = 1 then goto SKIP_ROW;


    /* B) Check if the current row is the FIRST ATD_ occurrence 
          (Note: If execution reached here, flag_swi_before MUST be 0) */
    if event = "ATD_" and flag_found_first_atd = 0 then do;

        /* Mark that we found it so we ignore any future events for this ID */
        flag_found_first_atd = 1;

        /* Capture current row info */
        BEN_IDT_ANO = BEN_IDT_ANO;
        /* Ensure you use the correct date variable name here (START vs START_DATE) */
        FIRST_ATD_DATE = START; 
        PSP_cur = PSP_SPE_COD;

        /* Now, we need the value from the absolute NEXT physical row. */
        next_obs_num = _n_ + 1;

        /* --- START INTERNAL SUB-LOOP (POINT) --- */
        /* Check if the next observation exists */
        if next_obs_num <= total_obs then do;
            
            /* Read the NEXT physical observation temporarily */
            set work.sorted_data point=next_obs_num nobs=total_obs_check;
            
            /* We don't need to check the ID here because the sort order 
               guarantees the next observation belongs to the same patient
               (unless it's the very last row of the entire dataset).
               If it is the last row, the condition above handles it. */
            
            PSP_next = PSP_SPE_COD; /* Grab specialty from the next row */
        end;
        else do;
            /* No next row exists (it's the very last row of sorted data) */
            PSP_next = ""; 
        end;
        /* --- END INTERNAL SUB-LOOP --- */

        /* Output this specific observation to the new dataset. */
        output sasdata1.chgto_ATD;
    end;

SKIP_ROW:
    /* Label jumped to if we already found the first ATD_ OR if SWI_ was found first */
run;

/* 2. Identify first SWI_ event and grab next row's specialty using POINT */
data sasdata1.chgto_SWI (keep=BEN_IDT_ANO PSP_cur PSP_next FIRST_SWI_DATE psy_meds);
    /* Read the sorted data normally to move observation by observation */
    set work.sorted_data nobs=total_obs;
    by BEN_IDT_ANO;

    /* --- RETAIN FLAGS --- */
    /* flag_found_first_swi: Tracks if we have already processed the first SWI_ (stops processing for ID) */
    /* flag_atd_before: Tracks if an ATD_ event was encountered BEFORE the first SWI_ */
    retain flag_found_first_swi 0
           flag_atd_before 0;

    /* Reset flags at the start of each new patient ID */
    if first.BEN_IDT_ANO then do;
        flag_found_first_swi = 0;
        flag_atd_before = 0;
    end;

    /* --- LOGIC: Detect ATD_ event BEFORE processing SWI_ logic --- */
    /* If the current row is ATD_ and we haven't found a SWI_ yet */
    if event = "ATD_" and flag_found_first_swi = 0 then do;
        flag_atd_before = 1; /* Set the block flag */
    end;
    /* ------------------------------------------------------------ */


    /* --- EXECUTION LOGIC --- */

    /* A) If we have already found the first SWI_, or IF AN ATD_ OCCURRED FIRST: */
    /* We skip processing entirely for this observation. */
    if flag_found_first_swi = 1 or flag_atd_before = 1 then goto SKIP_ROW;


    /* B) Check if the current row is the FIRST SWI_ occurrence 
          (Note: If execution reached here, flag_atd_before MUST be 0) */
    if event = "SWI_" and flag_found_first_swi = 0 then do;

        /* Mark that we found it so we ignore any future events for this ID */
        flag_found_first_swi = 1;

        /* Capture current row info */
        BEN_IDT_ANO = BEN_IDT_ANO;
        /* Ensure you use the correct date variable name here (START vs START_DATE) */
        FIRST_SWI_DATE = START; 
        PSP_cur = PSP_SPE_COD;

        /* Now, we need the value from the absolute NEXT physical row. */
        next_obs_num = _n_ + 1;

        /* --- START INTERNAL SUB-LOOP (POINT) --- */
        /* Check if the next observation exists */
        if next_obs_num <= total_obs then do;
            
            /* Read the NEXT physical observation temporarily */
            set work.sorted_data point=next_obs_num nobs=total_obs_check;
            
            /* We don't need to check the ID here because the sort order 
               guarantees the next observation belongs to the same patient
               (unless it's the very last row of the entire dataset).
               If it is the last row, the condition above handles it. */
            
            PSP_next = PSP_SPE_COD; /* Grab specialty from the next row */
        end;
        else do;
            /* No next row exists (it's the very last row of sorted data) */
            PSP_next = ""; 
        end;
        /* --- END INTERNAL SUB-LOOP --- */

        /* Output this specific observation to the new dataset. */
        output sasdata1.chgto_SWI;
    end;

SKIP_ROW:
    /* Label jumped to if we already found the first SWI_ OR if ATD_ was found first */
run;
