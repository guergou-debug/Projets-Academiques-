* ==============================================================================
* PROJET INDE (WBES 2025) — AJOUT DES VARIABLES EXTERNES OBJECTIFS (FUSION)
* ==============================================================================

clear all
set more off
capture log close

* --- CONFIGURATION ---
cd "C:\Projet Statistique-UEMOA\INDE\Data and Analysis"
local base_ind "indicateurs_wbes.dta" 
log using "01b_fusion_variables_objectives.log", replace text

* ==============================================================================
* 1. EXTRACTION DES NOUVELLES VARIABLES OBJECTIFS (INDE 2025)
* ==============================================================================

use "`base_ind'", clear
keep if country2 == "India" & sample == 1
keep idstd reg1 reg6 reg2 tax1 tax2 infor1 in2 in4 in9 in21 fin28

* Harmonisation des indicatrices codées 0/100 -> 0/1
* (reg1, reg2, tax1, in2, in4, fin28 sont des durées/comptes/% continus)
foreach v in reg6 tax2 infor1 in9 in21 {
    qui sum `v'
    if r(max) > 1 & r(max) <= 100 {
        replace `v' = `v' / 100
    }
}

* Renommage clair et explicite
rename reg1   temps_reglem_pct
rename reg6   visite_fiscale
rename reg2   nb_visites_fiscales
rename tax1   heures_conform_fisc
rename tax2   teledeclaration_fisc
rename infor1 conc_informelle_obj
rename in2    nb_coupures_mois
rename in4    pertes_elec_pct
rename in9    generateur
rename in21   perturb_internet
rename fin28  paiement_elec_pct

* Transformation log pour les variables de durée/compte asymétriques
gen ln_heures_fisc = ln(heures_conform_fisc) ///
    if heures_conform_fisc > 0 & !missing(heures_conform_fisc)
gen ln_nb_coupures = ln(1 + nb_coupures_mois) ///
    if !missing(nb_coupures_mois)

* Labellisation complète en français
label var temps_reglem_pct     "Temps dirigeants consacré aux régulations (%)"
label var visite_fiscale       "Visite ou contrôle des agents du fisc (0/1)"
label var nb_visites_fiscales  "Nombre de visites d'agents du fisc (12 mois)"
label var heures_conform_fisc  "Heures annuelles consacrées à la conformité fiscale"
label var ln_heures_fisc       "Log heures annuelles de conformité fiscale"
label var teledeclaration_fisc "Déclaration fiscale par voie électronique (0/1)"
label var conc_informelle_obj  "Concurrence effective de firmes informelles (0/1)"
label var nb_coupures_mois     "Nombre typique de coupures d'électricité par mois"
label var ln_nb_coupures       "Log(1 + nombre mensuel de coupures électriques)"
label var pertes_elec_pct      "Pertes dues aux coupures électriques (% des ventes)"
label var generateur           "Possède ou partage un générateur électrique (0/1)"
label var perturb_internet     "A subi des perturbations Internet (0/1)"
label var paiement_elec_pct    "Part des ventes payées par voie électronique (%)"

tempfile ajouts_obj
save `ajouts_obj', replace

* ==============================================================================
* 2. FUSION SUR "idstd" AVEC LA BASE PRÊTE EXISTANTE
* ==============================================================================

use "base_inde_prete.dta", clear
merge 1:1 idstd using `ajouts_obj'
tab _merge
keep if _merge == 3
drop _merge

* Déclaration svyset (conservée, mais rappelée par sécurité)
svyset idstd [pweight=wt], strata(strata_all) singleunit(centered)

* Contrôle de couverture et de variance (vérifier les indicateurs B-READY)
misstable summarize temps_reglem_pct visite_fiscale nb_visites_fiscales ///
    heures_conform_fisc teledeclaration_fisc conc_informelle_obj ///
    nb_coupures_mois pertes_elec_pct generateur perturb_internet paiement_elec_pct

sum temps_reglem_pct visite_fiscale nb_visites_fiscales heures_conform_fisc ///
    teledeclaration_fisc conc_informelle_obj nb_coupures_mois pertes_elec_pct ///
    generateur perturb_internet paiement_elec_pct

save "base_inde_prete_v2.dta", replace

log close