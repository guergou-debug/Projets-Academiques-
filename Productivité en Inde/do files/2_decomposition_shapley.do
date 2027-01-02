* ==============================================================================
* PROJET INDE (WBES 2025) — MODÈLES EMBOÎTÉS, COEFFS STANDARDISÉS & SHAPLEY
* ==============================================================================

clear all
set more off
capture log close

* --- CONFIGURATION ---
cd "C:\Projet Statistique-UEMOA\INDE\Data and Analysis"
use "base_inde_prete.dta", clear
capture mkdir "Figures"
log using "03_modeles_shapley_inde.log", replace text

* ==============================================================================
* 1. DÉFINITION DES BLOCS ET DE L'ÉCHANTILLON COMMUN STRICT
* ==============================================================================

* Bloc 1 : Facteurs internes à l'entreprise (I)
global bloc_I formation exp_dirigeant ln_salaire etats_audites ///
    capital_etranger certif_qualite site_web exportateur ///
    i.size age_firme age2

* Bloc 2 : Facteurs externes et institutionnels (E)
global bloc_E coupure_elec ln_heures_coup credit_contraint pret_bancaire ///
    obst_fin obst_corruption obst_fiscal obst_informel

* Bloc 3 : Contrôles structurels (C) — effets fixes secteur & région
global bloc_C i.stra_sector_id i.region_id

* Identifier l'échantillon commun complet (cas complets sur toutes les variables)
quietly reg ln_LP $bloc_I $bloc_E $bloc_C
gen byte esamp = e(sample)
tab esamp
di "Nombre d'observations de l'échantillon commun : " _N " -> " 
count if esamp == 1

* ==============================================================================
* 2. ESTIMATION DES MODÈLES EMBOÎTÉS PONDÉRÉS (SVY: REG)
* ==============================================================================

di _newline "=== MODÈLE 1 : FACTEURS INTERNES SEULS (+ CONTRÔLES) ==="
svy, subpop(esamp): reg ln_LP $bloc_I $bloc_C
estimates store M1_Interne
local r2_m1 = e(r2)
di "R2 (M1 Interne + Contrôles) = " %6.4f `r2_m1'

di _newline "=== MODÈLE 2 : FACTEURS EXTERNES SEULS (+ CONTRÔLES) ==="
svy, subpop(esamp): reg ln_LP $bloc_E $bloc_C
estimates store M2_Externe
local r2_m2 = e(r2)
di "R2 (M2 Externe + Contrôles) = " %6.4f `r2_m2'

di _newline "=== MODÈLE 3 : MODÈLE COMPLET (INTERNE + EXTERNE + CONTRÔLES) ==="
svy, subpop(esamp): reg ln_LP $bloc_I $bloc_E $bloc_C
estimates store M3_Complet
local r2_m3 = e(r2)
di "R2 (M3 Complet) = " %6.4f `r2_m3'

* Tableau comparatif propre dans la console (coefficients + erreurs-types + étoiles)
esttab M1_Interne M2_Externe M3_Complet, ///
    b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) ///
    keep(formation exp_dirigeant ln_salaire etats_audites ///
         capital_etranger certif_qualite site_web exportateur ///
         2.size 3.size age_firme age2 ///
         coupure_elec ln_heures_coup credit_contraint pret_bancaire ///
         obst_fin obst_corruption obst_fiscal obst_informel _cons) ///
    stats(N r2, fmt(%9.0fc %9.4f) labels("Observations" "R-deux")) ///
    mtitles("M1: Interne" "M2: Externe" "M3: Complet")

* Bonus : export direct en fichier LaTeX (.tex) pour votre rapport
esttab M1_Interne M2_Externe M3_Complet using "Table_Regressions_Inde.tex", replace ///
    booktabs b(4) se(4) star(* 0.10 ** 0.05 *** 0.01) label ///
    keep(formation exp_dirigeant ln_salaire etats_audites ///
         capital_etranger certif_qualite site_web exportateur ///
         2.size 3.size age_firme age2 ///
         coupure_elec ln_heures_coup credit_contraint pret_bancaire ///
         obst_fin obst_corruption obst_fiscal obst_informel _cons) ///
    stats(N r2, fmt(%9.0fc %9.4f) labels("Observations" "$R^2$")) ///
    mtitles("Modèle 1 (Interne)" "Modèle 2 (Externe)" "Modèle 3 (Complet)")


* Test joint de significativité de chaque bloc dans le modèle complet
di _newline "=== TESTS DE WALD JOINTS PAR BLOC (MODÈLE COMPLET) ==="
testparm formation exp_dirigeant ln_salaire etats_audites capital_etranger ///
    certif_qualite site_web exportateur i.size age_firme age2
testparm $bloc_E

* ==============================================================================
* 3. DIAGNOSTIC DE MULTICOLINÉARITÉ (VIF) & COEFFICIENTS STANDARDISÉS (BETA)
* ==============================================================================

di _newline "=== VÉRIFICATION MULTICOLINÉARITÉ (VIF PONDÉRÉ) ==="
quietly reg ln_LP $bloc_I $bloc_E $bloc_C [aw=wt] if esamp == 1
estat vif

di _newline "=== COEFFICIENTS STANDARDISÉS (BETA) — HIÉRARCHISATION ==="
* On crée des indicatrices explicites pour size afin de sortir tous les betas
gen byte taille_moyenne = (size == 2) if !missing(size)
gen byte taille_grande  = (size == 3) if !missing(size)

reg ln_LP formation exp_dirigeant ln_salaire etats_audites ///
    capital_etranger certif_qualite site_web exportateur ///
    taille_moyenne taille_grande age_firme age2 ///
    $bloc_E $bloc_C [aw=wt] if esamp == 1, beta

* ==============================================================================
* 4. DÉCOMPOSITION EXACTE DE SHAPLEY-OWEN DU R² (3 BLOCS : I, E, C)
* ==============================================================================

* Note : Le R2 d'une régression svy: reg est identique au R2 de reg [aw=wt].
* Calcul des 7 combinaisons possibles de blocs sur l'échantillon commun :
quietly reg ln_LP $bloc_I [aw=wt] if esamp == 1
local R2_I = e(r2)

quietly reg ln_LP $bloc_E [aw=wt] if esamp == 1
local R2_E = e(r2)

quietly reg ln_LP $bloc_C [aw=wt] if esamp == 1
local R2_C = e(r2)

quietly reg ln_LP $bloc_I $bloc_E [aw=wt] if esamp == 1
local R2_IE = e(r2)

quietly reg ln_LP $bloc_I $bloc_C [aw=wt] if esamp == 1
local R2_IC = e(r2)

quietly reg ln_LP $bloc_E $bloc_C [aw=wt] if esamp == 1
local R2_EC = e(r2)

quietly reg ln_LP $bloc_I $bloc_E $bloc_C [aw=wt] if esamp == 1
local R2_IEC = e(r2)

* Formule exacte de Shapley-Owen pour K = 3 blocs (6 permutations) :
local S_I = (1/3)*`R2_I' + (1/6)*(`R2_IE' - `R2_E') + (1/6)*(`R2_IC' - `R2_C') + (1/3)*(`R2_IEC' - `R2_EC')
local S_E = (1/3)*`R2_E' + (1/6)*(`R2_IE' - `R2_I') + (1/6)*(`R2_EC' - `R2_C') + (1/3)*(`R2_IEC' - `R2_IC')
local S_C = (1/3)*`R2_C' + (1/6)*(`R2_IC' - `R2_I') + (1/6)*(`R2_EC' - `R2_E') + (1/3)*(`R2_IEC' - `R2_IE')

local S_tot = `S_I' + `S_E' + `S_C'

local P_I = (`S_I' / `R2_IEC') * 100
local P_E = (`S_E' / `R2_IEC') * 100
local P_C = (`S_C' / `R2_IEC') * 100

* Part relative uniquement entre Interne et Externe (hors effets fixes)
local P_I_vs_E = (`S_I' / (`S_I' + `S_E')) * 100
local P_E_vs_I = (`S_E' / (`S_I' + `S_E')) * 100

di _newline "=================================================================="
di "RÉSULTATS DE LA DÉCOMPOSITION DE SHAPLEY-OWEN DU R² (INDE 2025)"
di "=================================================================="
di "R² des sous-modèles :"
di "  R²(I seuls)           = " %7.4f `R2_I'
di "  R²(E seuls)           = " %7.4f `R2_E'
di "  R²(C seuls)           = " %7.4f `R2_C'
di "  R²(I + E)             = " %7.4f `R2_IE'
di "  R²(I + C)             = " %7.4f `R2_IC'
di "  R²(E + C)             = " %7.4f `R2_EC'
di "  R²(Complet I + E + C) = " %7.4f `R2_IEC'
di "------------------------------------------------------------------"
di "Contributions de Shapley :"
di "  Bloc 1 - Facteurs internes (S_I)   = " %7.4f `S_I' " (" %5.2f `P_I' "% du R² total)"
di "  Bloc 2 - Facteurs externes (S_E)   = " %7.4f `S_E' " (" %5.2f `P_E' "% du R² total)"
di "  Bloc 3 - Contrôles sect/rég (S_C)  = " %7.4f `S_C' " (" %5.2f `P_C' "% du R² total)"
di "  Somme (S_I + S_E + S_C)            = " %7.4f `S_tot' " (vérif = R² complet)"
di "------------------------------------------------------------------"
di "Duel direct Interne vs Externe (sur la part hors contrôles) :"
di "  Part des Facteurs internes         = " %5.2f `P_I_vs_E' "%"
di "  Part des Facteurs externes         = " %5.2f `P_E_vs_I' "%"
di "=================================================================="

* ==============================================================================
* 5. GRAPHIQUE SHAPLEY POUR LE RAPPORT LATEX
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
        2 "Facteurs externes" ///
        3 "Effets fixes (secteur & région)"
    label values bloc lbl_bloc

    graph bar (asis) part_pct, over(bloc) ///
        bar(1, color(navy)) ///
        blabel(bar, format(%4.1f) size(medium)) ///
        ytitle("Contribution au R² total (%)") ylabel(0(10)80, grid) ///
        title("Décomposition de Shapley--Owen de la variance expliquée", size(medlarge)) ///
        subtitle("Inde (WBES 2025) — R² total = `: di %4.3f `R2_IEC''") ///
        graphregion(color(white)) plotregion(color(white))

    graph export "Figures/fig5_shapley_R2.pdf", replace
restore

log close