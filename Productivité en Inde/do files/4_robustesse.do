* ==============================================================================
* PROJET INDE (WBES 2025) — ANALYSES DE ROBUSTESSE & HÉTÉROGÉNÉITÉ
* ==============================================================================

clear all
set more off
capture log close

* --- CONFIGURATION ---
cd "C:\Projet Statistique-UEMOA\INDE\Data and Analysis"
use "base_inde_prete_v2.dta", clear
capture mkdir "Figures"
log using "04_robustesse_inde.log", replace text

* --- DÉFINITION DES BLOCS DE RÉFÉRENCE (SPÉCIFICATION 100% OBJECTIVE) ---
global bloc_I formation exp_dirigeant ln_salaire etats_audites ///
    capital_etranger certif_qualite site_web exportateur ///
    i.size age_firme age2

global bloc_E_obj coupure_elec ln_heures_coup generateur perturb_internet ///
    credit_contraint pret_bancaire ///
    temps_reglem_pct nb_visites_fiscales ln_heures_fisc teledeclaration_fisc ///
    conc_informelle_obj

global bloc_C i.stra_sector_id i.region_id

* ==============================================================================
* 1. HÉTÉROGÉNÉITÉ SECTORIELLE (MANUF. VS SERVICES) & VALEUR AJOUTÉE (ln_VA)
* ==============================================================================

di _newline "=== 1A. ESTIMATIONS SÉPARÉES : MANUFACTURIER VS SERVICES (ln_LP) ==="
quietly reg ln_LP $bloc_I $bloc_E_obj $bloc_C
gen byte esamp_base = e(sample)

svy, subpop(if esamp_base == 1 & sector_ms_id == 1): reg ln_LP $bloc_I $bloc_E_obj $bloc_C
estimates store R_Manuf_LP

svy, subpop(if esamp_base == 1 & sector_ms_id == 2): reg ln_LP $bloc_I $bloc_E_obj $bloc_C
estimates store R_Serv_LP

di _newline "=== 1B. MANUFACTURIER : VALEUR AJOUTÉE (ln_VA) + CAPITAL (ln_capital) ==="
quietly reg ln_VA $bloc_I ln_capital $bloc_E_obj $bloc_C if sector_ms_id == 1
gen byte esamp_va = e(sample)
count if esamp_va == 1

svy, subpop(esamp_va): reg ln_VA $bloc_I ln_capital $bloc_E_obj $bloc_C
estimates store R_Manuf_VA

esttab R_Manuf_LP R_Serv_LP R_Manuf_VA, ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    keep(ln_salaire ln_capital formation etats_audites site_web ///
        2.size 3.size coupure_elec ln_heures_coup credit_contraint ///
        pret_bancaire temps_reglem_pct conc_informelle_obj _cons) ///
    stats(N r2, fmt(%9.0fc %9.4f) labels("Observations" "R-deux")) ///
    mtitles("Manuf (ln_LP)" "Services (ln_LP)" "Manuf (ln_VA + K)")

* --- Décomposition de Shapley-Owen sur la Valeur Ajoutée (Manufacturier) ---
quietly reg ln_VA $bloc_I ln_capital [aw=wt] if esamp_va == 1
local R2_I = e(r2)

quietly reg ln_VA $bloc_E_obj [aw=wt] if esamp_va == 1
local R2_E = e(r2)

quietly reg ln_VA $bloc_C [aw=wt] if esamp_va == 1
local R2_C = e(r2)

quietly reg ln_VA $bloc_I ln_capital $bloc_E_obj [aw=wt] if esamp_va == 1
local R2_IE = e(r2)

quietly reg ln_VA $bloc_I ln_capital $bloc_C [aw=wt] if esamp_va == 1
local R2_IC = e(r2)

quietly reg ln_VA $bloc_E_obj $bloc_C [aw=wt] if esamp_va == 1
local R2_EC = e(r2)

quietly reg ln_VA $bloc_I ln_capital $bloc_E_obj $bloc_C [aw=wt] if esamp_va == 1
local R2_IEC = e(r2)

local S_I = (1/3)*`R2_I' + (1/6)*(`R2_IE' - `R2_E') + (1/6)*(`R2_IC' - `R2_C') + (1/3)*(`R2_IEC' - `R2_EC')
local S_E = (1/3)*`R2_E' + (1/6)*(`R2_IE' - `R2_I') + (1/6)*(`R2_EC' - `R2_C') + (1/3)*(`R2_IEC' - `R2_IC')
local S_C = (1/3)*`R2_C' + (1/6)*(`R2_IC' - `R2_I') + (1/6)*(`R2_EC' - `R2_E') + (1/3)*(`R2_IEC' - `R2_IE')

local P_I = (`S_I' / `R2_IEC') * 100
local P_E = (`S_E' / `R2_IEC') * 100
local P_C = (`S_C' / `R2_IEC') * 100
local P_I_vs_E = (`S_I' / (`S_I' + `S_E')) * 100
local P_E_vs_I = (`S_E' / (`S_I' + `S_E')) * 100

di _newline "=== SHAPLEY-OWEN SUR VALEUR AJOUTÉE (MANUFACTURIER, ln_VA) ==="
di "  R² complet (I+K, E, C)        = " %6.4f `R2_IEC'
di "  Part Facteurs internes (+ K)  = " %5.2f `P_I' "%"
di "  Part Facteurs externes (obj.) = " %5.2f `P_E' "%"
di "  Part Contrôles sect/rég       = " %5.2f `P_C' "%"
di "  Duel Interne vs Externe       = " %5.2f `P_I_vs_E' "% vs " %5.2f `P_E_vs_I' "%"

* ==============================================================================
* 2. ROBUSTESSE : INTÉGRATION DE L'INSÉCURITÉ (obst_crime)
* ==============================================================================

di _newline "=== 2. AJOUT DE L'OBSTACLE CRIMINALITÉ (obst_crime) ==="
quietly reg ln_LP $bloc_I $bloc_E_obj obst_crime $bloc_C
gen byte esamp_crime = e(sample)
count if esamp_crime == 1

svy, subpop(esamp_crime): reg ln_LP $bloc_I $bloc_E_obj obst_crime $bloc_C
estimates store R_Crime

di "Effet propre de obst_crime :"
lincom obst_crime

* --- Shapley rapide avec obst_crime inclus dans le bloc externe ---
quietly reg ln_LP $bloc_I [aw=wt] if esamp_crime == 1
local R2_I = e(r2)

quietly reg ln_LP $bloc_E_obj obst_crime [aw=wt] if esamp_crime == 1
local R2_E = e(r2)

quietly reg ln_LP $bloc_C [aw=wt] if esamp_crime == 1
local R2_C = e(r2)

quietly reg ln_LP $bloc_I $bloc_E_obj obst_crime [aw=wt] if esamp_crime == 1
local R2_IE = e(r2)

quietly reg ln_LP $bloc_I $bloc_C [aw=wt] if esamp_crime == 1
local R2_IC = e(r2)

quietly reg ln_LP $bloc_E_obj obst_crime $bloc_C [aw=wt] if esamp_crime == 1
local R2_EC = e(r2)

quietly reg ln_LP $bloc_I $bloc_E_obj obst_crime $bloc_C [aw=wt] if esamp_crime == 1
local R2_IEC = e(r2)

local S_I = (1/3)*`R2_I' + (1/6)*(`R2_IE' - `R2_E') + (1/6)*(`R2_IC' - `R2_C') + (1/3)*(`R2_IEC' - `R2_EC')
local S_E = (1/3)*`R2_E' + (1/6)*(`R2_IE' - `R2_I') + (1/6)*(`R2_EC' - `R2_C') + (1/3)*(`R2_IEC' - `R2_IC')
local S_C = (1/3)*`R2_C' + (1/6)*(`R2_IC' - `R2_I') + (1/6)*(`R2_EC' - `R2_E') + (1/3)*(`R2_IEC' - `R2_IE')

di _newline "=== SHAPLEY-OWEN AVEC obst_crime ==="
di "  R² complet = " %6.4f `R2_IEC'
di "  Interne    = " %5.2f (`S_I'/`R2_IEC')*100 "%"
di "  Externe    = " %5.2f (`S_E'/`R2_IEC')*100 "%"
di "  Contrôles  = " %5.2f (`S_C'/`R2_IEC')*100 "%"

* ==============================================================================
* 3. RÉGRESSIONS PAR QUANTILES (q10, q25, q50, q75, q90) + GRAPHIQUE
* ==============================================================================

di _newline "=== 3. RÉGRESSIONS PAR QUANTILES PONDÉRÉES ==="

* Normalisation des poids pour la stabilité numérique de qreg
capture drop wt_norm
qui sum wt if esamp_base == 1
gen double wt_norm = wt / r(mean)

tempname mem_q
tempfile t_quantiles
postfile `mem_q' int(q) ///
    double(b_sal se_sal b_cred se_cred b_elec se_elec b_reg se_reg) ///
    using `t_quantiles', replace

foreach q in 10 25 50 75 90 {
    local qq = `q' / 100
    di _newline "--- Quantile q = `qq' ---"

    capture quietly qreg ln_LP $bloc_I $bloc_E_obj $bloc_C [pw=wt_norm] if esamp_base == 1, ///
        quantile(`qq') vce(robust) wlsiter(50) iterate(1000)
    if _rc != 0 {
        di "Note : repli sur [aw=wt_norm], vce(iid) pour q = `qq' (VCE robuste non convergée)"
        quietly qreg ln_LP $bloc_I $bloc_E_obj $bloc_C [aw=wt_norm] if esamp_base == 1, ///
            quantile(`qq') vce(iid) wlsiter(50) iterate(1000)
    }
    estimates store Q`q'

    post `mem_q' (`q') ///
        (_b[ln_salaire])       (_se[ln_salaire]) ///
        (_b[credit_contraint]) (_se[credit_contraint]) ///
        (_b[ln_heures_coup])   (_se[ln_heures_coup]) ///
        (_b[temps_reglem_pct]) (_se[temps_reglem_pct])
}
postclose `mem_q'

esttab Q10 Q25 Q50 Q75 Q90, ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    keep(ln_salaire 2.size 3.size site_web etats_audites ///
        coupure_elec ln_heures_coup credit_contraint pret_bancaire ///
        temps_reglem_pct conc_informelle_obj _cons) ///
    mtitles("q10" "q25" "q50 (Médiane)" "q75" "q90")

* --- Graphique d'évolution des coefficients clés le long des quantiles ---
preserve
    use `t_quantiles', clear
    list, clean noobs

    foreach v in sal cred elec reg {
        gen lo_`v' = b_`v' - 1.96 * se_`v'
        gen hi_`v' = b_`v' + 1.96 * se_`v'
    }

    twoway ///
        (rarea lo_cred hi_cred q, color(cranberry%20) lwidth(none)) ///
        (connected b_cred q, lcolor(cranberry) mcolor(cranberry) msymbol(O) lwidth(medthick)) ///
        (rarea lo_elec hi_elec q, color(navy%20) lwidth(none)) ///
        (connected b_elec q, lcolor(navy) mcolor(navy) msymbol(D) lwidth(medthick) lpattern(dash)), ///
        yline(0, lcolor(gs8) lpattern(dot)) ///
        xlabel(10 "q10" 25 "q25" 50 "q50" 75 "q75" 90 "q90", labsize(small)) ///
        ylabel(, labsize(small) angle(0) grid) ///
        xtitle("Quantile conditionnel de productivité (ln_LP)", size(small) margin(t=2)) ///
        ytitle("Effet estimé (avec IC à 95%)", size(small) margin(r=2)) ///
        title("Effet asymétrique des contraintes externes par quantile", ///
            size(medium) span margin(b=1.5)) ///
        subtitle("Inde (WBES 2025) — régressions quantiles pondérées", ///
            size(small) span margin(b=2)) ///
        legend(order(2 "Crédit contraint" 4 "Log(1 + heures coupures élec.)") ///
            rows(1) position(6) size(small) region(lcolor(none)) span) ///
        graphregion(color(white) margin(medium)) ///
        plotregion(color(white) margin(small)) ///
        xsize(9.5) ysize(6) scale(0.85) ///
        name(fig7, replace)

    graph export "Figures/fig7_quantiles_inde.pdf", replace
restore

* ==============================================================================
* 4. TRAITEMENT DE L'ENDOGÉNÉITÉ : 2SLS LEAVE-ONE-OUT (RÉGION x SECTEUR)
* ==============================================================================

di _newline "=== 4. ESTIMATION 2SLS AVEC INSTRUMENTS LEAVE-ONE-OUT ==="

* Construction des moyennes locales-sectorielles hors firme i (leave-one-out)
capture drop sum_cred n_cred iv_credit sum_elec n_elec iv_elec

bysort region_id stra_sector_id: ///
    egen double sum_cred = total(cond(esamp_base == 1, credit_contraint, 0))
bysort region_id stra_sector_id: ///
    egen int n_cred = total(esamp_base == 1 & !missing(credit_contraint))
gen double iv_credit = (sum_cred - credit_contraint) / (n_cred - 1) ///
    if esamp_base == 1 & n_cred > 1

bysort region_id stra_sector_id: ///
    egen double sum_elec = total(cond(esamp_base == 1, ln_heures_coup, 0))
bysort region_id stra_sector_id: ///
    egen int n_elec = total(esamp_base == 1 & !missing(ln_heures_coup))
gen double iv_elec = (sum_elec - ln_heures_coup) / (n_elec - 1) ///
    if esamp_base == 1 & n_elec > 1

sum iv_credit iv_elec if esamp_base == 1

* Liste des facteurs externes hors les deux variables instrumentées
global bloc_E_exog coupure_elec generateur perturb_internet pret_bancaire ///
    temps_reglem_pct nb_visites_fiscales ln_heures_fisc ///
    teledeclaration_fisc conc_informelle_obj

* A. Estimation 2SLS tenant compte du plan de sondage (svy)
svy, subpop(esamp_base): ivregress 2sls ln_LP $bloc_I $bloc_E_exog $bloc_C ///
    (credit_contraint ln_heures_coup = iv_credit iv_elec)
estimates store R_2SLS_svy

* B. Diagnostic de première étape (force des instruments)
ivregress 2sls ln_LP $bloc_I $bloc_E_exog $bloc_C ///
    (credit_contraint ln_heures_coup = iv_credit iv_elec) ///
    [aw=wt] if esamp_base == 1, vce(robust)
estat firststage

log close