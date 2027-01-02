* ==============================================================================
* PROJET STATISTIQUE (GROUPE AANZF) — PRÉPARATION DE LA BASE INDE (WBES 2025)
* ==============================================================================
clear all
set more off
capture log close

* --- CONFIGURATION À ADAPTER ---
cd "C:\Projet Statistique-UEMOA\INDE\Data and Analysis" // Dossier contenant vos deux bases
local base_ind  "indicateurs_wbes.dta"
local base_prod "productivite_wbes.dta"

log using "01_preparation_inde.log", replace text

* ==============================================================================
* 1. FILTRAGE SUR L'INDE (2025) & SÉLECTION (BASE INDICATEURS)
* ==============================================================================
use "`base_ind'", clear

* Garder uniquement la dernière vague d'enquête pour l'Inde (N = 10 479)
keep if country2 == "India" & sample == 1
count

* Sélection des variables exactes présentes dans la base Indicateurs
keep idstd wt strata country2 fyear sample ///
     size isic_v4 sector_MS stra_sector a2x a2 ///
     wk1 wk8 t2 car7 t1 t5 tr16 car1 ///
     in16 in15 fin34 fin14 fin16 corr11 reg5 infor2 ///
     crime1 crime2 crime10 crime3 crime8

tempfile inde_ind
save `inde_ind', replace

* ==============================================================================
* 2. FUSION (CROISEMENT) AVEC LA BASE PRODUCTIVITÉ SUR "idstd"
* ==============================================================================
use "`base_prod'", clear

* On ne garde que idstd, strata_all et les variables de productivité/agrégats
keep idstd strata_all d2_l1 VA_l1 d2_gdp09 n2a_gdp09 n2e_gdp09 n7a_gdp09 l1

merge 1:1 idstd using `inde_ind'

* Vérifier le taux d'appariement et ne conserver que l'Inde 2025 appariée
tab _merge
keep if _merge == 3
drop _merge
count

* ==============================================================================
* 3. HARMONISATION DES ÉCHELLES BINAIRES (0/100 -> 0/1)
* ==============================================================================
* Dans la base Indicateurs, ces variables sont codées 0 ou 100
* (Note : crime2 et crime3 sont des % des ventes, on ne les divise pas par 100)
local vars_bin wk1 t2 car7 t1 t5 tr16 in16 fin34 fin14 fin16 ///
               corr11 reg5 infor2 crime1 crime10 crime8

foreach v of local vars_bin {
    qui sum `v'
    if r(max) > 1 & r(max) <= 100 {
        replace `v' = `v' / 100
    }
}

* ==============================================================================
* 4. CRÉATION DES VARIABLES ANALYTIQUES (LOGARITHMES, RATIOS, CARRÉS)
* ==============================================================================

* --- A. Variables dépendantes (déjà déflatées en USD 2009 et divisées par l1) ---
rename d2_l1 prod_travail
rename VA_l1 va_travail

gen ln_LP = ln(prod_travail) if prod_travail > 0 & !missing(prod_travail)
gen ln_VA = ln(va_travail)   if va_travail > 0   & !missing(va_travail)

* --- B. Facteurs internes ---
rename wk1  formation
rename wk8  exp_dirigeant
rename t2   etats_audites
rename car7 capital_etranger
rename t1   certif_qualite
rename t5   site_web
rename tr16 exportateur
rename car1 age_firme

* Âge au carré
gen age2 = age_firme^2

* Salaire moyen annuel par travailleur (en USD 2009) et log
gen salaire_moy = n2a_gdp09 / l1 if n2a_gdp09 > 0 & l1 > 0
gen ln_salaire  = ln(salaire_moy)

* Capital par travailleur (en USD 2009, utile pour le manufacturier) et log
gen cap_travail = n7a_gdp09 / l1 if n7a_gdp09 > 0 & l1 > 0
gen ln_capital  = ln(cap_travail)

* Logs des agrégats (pour vérifications ou fonction de production)
gen ln_ventes   = ln(d2_gdp09)  if d2_gdp09 > 0
gen ln_eff      = ln(l1)        if l1 > 0
gen ln_intrants = ln(n2e_gdp09) if n2e_gdp09 > 0

* --- C. Facteurs externes / institutionnels ---
rename in16   coupure_elec
rename in15   heures_coup_mois
rename fin34  credit_contraint
rename fin14  pret_bancaire
rename fin16  obst_fin
rename corr11 obst_corruption
rename reg5   obst_fiscal
rename infor2 obst_informel

* Criminalité & sécurité (bloc externe / robustesse)
rename crime1  paie_securite
rename crime2  cout_securite_pct
rename crime10 victime_vol
rename crime3  pertes_vol_pct
rename crime8  obst_crime

* Log(1 + heures mensuelles de coupures) pour gérer les entreprises sans coupure (=0)
gen ln_heures_coup = ln(1 + heures_coup_mois) if !missing(heures_coup_mois)

* --- D. Encodage numérique des variables catégorielles texte ---
encode sector_MS,   gen(sector_ms_id)
encode stra_sector, gen(stra_sector_id)
encode a2x,         gen(region_id)

* ==============================================================================
* 5. LABELLISATION EN FRANÇAIS & PLAN DE SONDAGE (SVY)
* ==============================================================================
label var ln_LP             "Log productivité du travail (ventes/travailleur, USD 2009)"
label var prod_travail      "Ventes réelles par travailleur (USD 2009)"
label var ln_VA             "Log valeur ajoutée par travailleur (USD 2009, manuf.)"
label var va_travail        "Valeur ajoutée réelle par travailleur (USD 2009, manuf.)"

label var formation         "Offre une formation formelle aux salariés (0/1)"
label var exp_dirigeant     "Expérience du dirigeant dans le secteur (années)"
label var ln_salaire        "Log salaire moyen annuel par travailleur (USD 2009)"
label var etats_audites     "États financiers audités par un externe (0/1)"
label var capital_etranger  "Participation étrangère au capital >= 10% (0/1)"
label var certif_qualite    "Certification qualité internationale (0/1)"
label var site_web          "Possède son propre site web (0/1)"
label var exportateur       "Exportateur direct >= 10% des ventes (0/1)"
label var age_firme         "Âge de l'établissement (années)"
label var age2              "Âge de l'établissement au carré"
label var ln_capital        "Log stock de capital par travailleur (USD 2009)"

label var coupure_elec      "A subi des coupures d'électricité (0/1)"
label var heures_coup_mois  "Durée totale des coupures par mois (heures)"
label var ln_heures_coup    "Log(1 + heures mensuelles de coupures électriques)"
label var credit_contraint  "Crédit partiellement ou totalement contraint (0/1)"
label var pret_bancaire     "Détient un prêt ou une ligne de crédit bancaire (0/1)"
label var obst_fin          "Financement = obstacle majeur ou très sévère (0/1)"
label var obst_corruption   "Corruption = obstacle majeur ou très sévère (0/1)"
label var obst_fiscal       "Administration fiscale = obstacle majeur ou sévère (0/1)"
label var obst_informel     "Concurrence informelle = obstacle majeur ou sévère (0/1)"

label var paie_securite     "Paie pour des services de sécurité (0/1)"
label var cout_securite_pct "Coût annuel de la sécurité (% des ventes)"
label var victime_vol       "A subi des pertes par vol ou vandalisme (0/1)"
label var pertes_vol_pct    "Pertes dues au vol/vandalisme (% des ventes)"
label var obst_crime        "Criminalité/vol/désordre = obstacle majeur ou sévère (0/1)"

* Déclaration officielle du plan de sondage WBES
svyset idstd [pweight=wt], strata(strata_all) singleunit(centered)

* ==============================================================================
* 6. CONTRÔLES QUALITÉ & SAUVEGARDE FINALE
* ==============================================================================
svydescribe

misstable summarize ln_LP ln_VA formation exp_dirigeant ln_salaire etats_audites ///
                    capital_etranger certif_qualite site_web exportateur age_firme ///
                    coupure_elec heures_coup_mois credit_contraint pret_bancaire ///
                    obst_fin obst_corruption obst_fiscal obst_informel ///
                    paie_securite cout_securite_pct victime_vol pertes_vol_pct obst_crime

save "base_inde_prete.dta", replace
log close
