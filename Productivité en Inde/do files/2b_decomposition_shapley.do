* ==============================================================================
* PROJET INDE (WBES 2025) — MODÈLES & SHAPLEY AVEC BLOC EXTERNE 100% OBJECTIF
* ==============================================================================

clear all
set more off
capture log close

* --- CONFIGURATION ---
cd "C:\Projet Statistique-UEMOA\INDE\Data and Analysis"
use "base_inde_prete_v2.dta", clear
capture mkdir "Figures"
log using "03b_shapley_bloc_objectif.log", replace text

* ==============================================================================
* 1. DÉFINITION DES BLOCS (BLOC EXTERNE 100% OBJECTIF)
* ==============================================================================

* Bloc 1 : Facteurs internes (identique au modèle de référence)
global bloc_I formation exp_dirigeant ln_salaire etats_audites ///
    capital_etranger certif_qualite site_web exportateur ///
    i.size age_firme age2

* Bloc 2 : Facteurs externes OBJECTIFS uniquement (aucune variable de perception)
*   - Infrastructures : coupure_elec, ln_heures_coup, generateur, perturb_internet
*   - Finance         : credit_contraint, pret_bancaire
*   - Régulation/Fisc : temps_reglem_pct, nb_visites_fiscales, ln_heures_fisc, teledeclaration_fisc
*   - Marché informel : conc_informelle_obj
global bloc_E_obj coupure_elec ln_heures_coup generateur perturb_internet ///
    credit_contraint pret_bancaire ///
    temps_reglem_pct nb_visites_fiscales ln_heures_fisc teledeclaration_fisc ///
    conc_informelle_obj

* Bloc 3 : Contrôles structurels (secteur & région)
global bloc_C i.stra_sector_id i.region_id

* Échantillon commun strict sur toutes les variables
quietly reg ln_LP $bloc_I $bloc_E_obj $bloc_C
gen byte esamp_obj = e(sample)
di "Observations dans l'échantillon commun (bloc objectif) :"
count if esamp_obj == 1

* ==============================================================================
* 2. MODÈLES EMBOÎTÉS PONDÉRÉS (SVY: REG)
* ==============================================================================

svy, subpop(esamp_obj): reg ln_LP $bloc_I $bloc_C
estimates store M1_Int_obj

svy, subpop(esamp_obj): reg ln_LP $bloc_E_obj $bloc_C
estimates store M2_Ext_obj

svy, subpop(esamp_obj): reg ln_LP $bloc_I $bloc_E_obj $bloc_C
estimates store M3_Comp_obj

* Tableau comparatif propre (avec esttab)
esttab M1_Int_obj M2_Ext_obj M3_Comp_obj, ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    keep(formation exp_dirigeant ln_salaire etats_audites ///
        capital_etranger certif_qualite site_web exportateur ///
        2.size 3.size age_firme age2 ///
        coupure_elec ln_heures_coup generateur perturb_internet ///
        credit_contraint pret_bancaire ///
        temps_reglem_pct nb_visites_fiscales ln_heures_fisc teledeclaration_fisc ///
        conc_informelle_obj _cons) ///
    stats(N r2, fmt(%9.0fc %9.4f) labels("Observations" "R-deux")) ///
    mtitles("M1: Interne" "M2: Ext. Objectif" "M3: Complet Obj.")

* Test joint de significativité du bloc externe objectif
di _newline "=== TEST DE WALD JOINT — BLOC EXTERNE OBJECTIF ==="
testparm $bloc_E_obj

* ==============================================================================
* 3. MULTICOLINÉARITÉ (VIF) & COEFFICIENTS STANDARDISÉS (BETA)
* ==============================================================================

quietly reg ln_LP $bloc_I $bloc_E_obj $bloc_C [aw=wt] if esamp_obj == 1
estat vif
capture drop taille_moyenne taille_grande
gen byte taille_moyenne = (size == 2) if !missing(size)
gen byte taille_grande  = (size == 3) if !missing(size)

reg ln_LP formation exp_dirigeant ln_salaire etats_audites ///
    capital_etranger certif_qualite site_web exportateur ///
    taille_moyenne taille_grande age_firme age2 ///
    $bloc_E_obj $bloc_C [aw=wt] if esamp_obj == 1, beta

* ==============================================================================
* 4. DÉCOMPOSITION EXACTE DE SHAPLEY-OWEN DU R² (BLOC EXTERNE OBJECTIF)
* ==============================================================================

quietly reg ln_LP $bloc_I [aw=wt] if esamp_obj == 1
local R2_I = e(r2)

quietly reg ln_LP $bloc_E_obj [aw=wt] if esamp_obj == 1
local R2_E = e(r2)

quietly reg ln_LP $bloc_C [aw=wt] if esamp_obj == 1
local R2_C = e(r2)

quietly reg ln_LP $bloc_I $bloc_E_obj [aw=wt] if esamp_obj == 1
local R2_IE = e(r2)

quietly reg ln_LP $bloc_I $bloc_C [aw=wt] if esamp_obj == 1
local R2_IC = e(r2)

quietly reg ln_LP $bloc_E_obj $bloc_C [aw=wt] if esamp_obj == 1
local R2_EC = e(r2)

quietly reg ln_LP $bloc_I $bloc_E_obj $bloc_C [aw=wt] if esamp_obj == 1
local R2_IEC = e(r2)

local S_I = (1/3)*`R2_I' + (1/6)*(`R2_IE' - `R2_E') + (1/6)*(`R2_IC' - `R2_C') + (1/3)*(`R2_IEC' - `R2_EC')
local S_E = (1/3)*`R2_E' + (1/6)*(`R2_IE' - `R2_I') + (1/6)*(`R2_EC' - `R2_C') + (1/3)*(`R2_IEC' - `R2_IC')
local S_C = (1/3)*`R2_C' + (1/6)*(`R2_IC' - `R2_I') + (1/6)*(`R2_EC' - `R2_E') + (1/3)*(`R2_IEC' - `R2_IE')

local S_tot = `S_I' + `S_E' + `S_C'

local P_I = (`S_I' / `R2_IEC') * 100
local P_E = (`S_E' / `R2_IEC') * 100
local P_C = (`S_C' / `R2_IEC') * 100

local P_I_vs_E = (`S_I' / (`S_I' + `S_E')) * 100
local P_E_vs_I = (`S_E' / (`S_I' + `S_E')) * 100

di _newline "=================================================================="
di "SHAPLEY-OWEN DU R² — SPÉCIFICATION 100% OBJECTIVE (INDE 2025)"
di "=================================================================="
di "  R²(I seuls)                       = " %7.4f `R2_I'
di "  R²(E_obj seuls)                   = " %7.4f `R2_E'
di "  R²(C seuls)                       = " %7.4f `R2_C'
di "  R²(Complet I + E + C)             = " %7.4f `R2_IEC'
di "------------------------------------------------------------------"
di "  Bloc 1 - Facteurs internes (S_I)     = " %7.4f `S_I' " (" %5.2f `P_I' "% du R² total)"
di "  Bloc 2 - Facteurs externes obj (S_E) = " %7.4f `S_E' " (" %5.2f `P_E' "% du R² total)"
di "  Bloc 3 - Contrôles sect/rég (S_C)    = " %7.4f `S_C' " (" %5.2f `P_C' "% du R² total)"
di "  Somme (S_I + S_E + S_C)              = " %7.4f `S_tot'
di "------------------------------------------------------------------"
di "  Duel Interne vs Externe (hors C)     = " %5.2f `P_I_vs_E' "% vs " %5.2f `P_E_vs_I' "%"
di "=================================================================="

* ==============================================================================
* 5. GRAPHIQUE SHAPLEY (BLOC OBJECTIF)
* ==============================================================================

preserve
    clear
    set obs 3
    gen bloc = _n
    gen part_pct = .
    replace part_pct = `P_I' in 1
    replace part_pct = `P_E' in 2
    replace part_pct = `P_C' in 3

    label define lbl_bloc 1 "Facteurs internes" ///
        2 "Facteurs externes (objectifs)" ///
        3 "Effets fixes (secteur & région)"
    label values bloc lbl_bloc

    graph bar (asis) part_pct, ///
        over(bloc, gap(45) label(labsize(small))) ///
        bar(1, color(navy)) ///
        blabel(bar, position(outside) format(%4.1f) size(small) gap(1.5)) ///
        ytitle("Contribution au R² total (%)", size(small) margin(r=2)) ///
        ylabel(0(10)80, grid labsize(small) angle(0)) ///
        title("Décomposition de Shapley--Owen (bloc externe objectif)", ///
            size(medium) span margin(b=1.5)) ///
        subtitle("Inde (WBES 2025) — R² total = `: di %4.3f `R2_IEC''", ///
            size(small) span margin(b=2)) ///
        graphregion(color(white) margin(medium)) ///
        plotregion(color(white) margin(t=6 b=1 l=2 r=2)) ///
        xsize(9.5) ysize(6) scale(0.85) ///
        name(fig6, replace)

    graph export "Figures/fig6_shapley_objectif_R2.pdf", replace
restore

log close