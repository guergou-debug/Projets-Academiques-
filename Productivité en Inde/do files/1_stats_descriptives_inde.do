* ==============================================================================
* PROJET INDE (WBES 2025) — STATISTIQUES DESCRIPTIVES PONDÉRÉES & GRAPHIQUES
* ==============================================================================

clear all
set more off
capture log close

* --- CONFIGURATION ---
cd "C:\Projet Statistique-UEMOA\INDE\Data and Analysis"
use "base_inde_prete.dta", clear
capture mkdir "Figures"
log using "02_stats_descriptives_inde.log", replace text

* Vérification du plan de sondage
svyset

* ==============================================================================
* 1. STRUCTURE PONDÉRÉE DE L'ÉCHANTILLON (TAILLE, SECTEUR, RÉGIONS)
* ==============================================================================

di _newline "=== 1. STRUCTURE PONDÉRÉE DE L'ÉCHANTILLON ==="
svy: proportion size
svy: proportion sector_ms_id
svy: proportion stra_sector_id
svy: proportion region_id

* ==============================================================================
* 2. TABLEAU 1 : STATISTIQUES DESCRIPTIVES GLOBALES PONDÉRÉES
* ==============================================================================

local vars_all ln_LP prod_travail ln_VA va_travail ///
    formation exp_dirigeant ln_salaire salaire_moy ///
    etats_audites capital_etranger certif_qualite site_web exportateur ///
    age_firme ln_capital ///
    coupure_elec heures_coup_mois ln_heures_coup ///
    credit_contraint pret_bancaire obst_fin ///
    obst_corruption obst_fiscal obst_informel obst_crime

tempname mem_glob
tempfile t_glob
postfile `mem_glob' str22(Variable) int(N) double(Moy_Pond ET_Pond Min Max) ///
    using `t_glob', replace

foreach v of local vars_all {
    qui sum `v'
    local vmin = r(min)
    local vmax = r(max)

    qui svy: mean `v'
    local nobs = e(N)
    matrix b = e(b)
    local moy = b[1,1]

    qui estat sd
    matrix sd = r(sd)
    local et = sd[1,1]

    post `mem_glob' ("`v'") (`nobs') (`moy') (`et') (`vmin') (`vmax')
}
postclose `mem_glob'

preserve
    use `t_glob', clear
    list, clean noobs
    export excel using "Table_Stats_Inde_2025.xlsx", ///
        sheet("1_Global") firstrow(variables) replace
restore

* ==============================================================================
* 3. TABLEAU 2 : VENTILATION PAR TAILLE + TEST DE WALD
* ==============================================================================

local vars_comp ln_LP prod_travail ///
    formation exp_dirigeant ln_salaire etats_audites ///
    capital_etranger certif_qualite site_web exportateur age_firme ///
    coupure_elec heures_coup_mois credit_contraint pret_bancaire ///
    obst_fin obst_corruption obst_fiscal obst_informel obst_crime

tempname mem_size
tempfile t_size
postfile `mem_size' str22(Variable) double(Petite Moyenne Grande p_Wald) ///
    using `t_size', replace

foreach v of local vars_comp {
    qui svy: mean `v', over(size)
    matrix b = e(b)
    local m1 = b[1,1]
    local m2 = b[1,2]
    local m3 = b[1,3]

    qui test _b[c.`v'@1.size] = _b[c.`v'@2.size] = _b[c.`v'@3.size]
    local pval = r(p)

    post `mem_size' ("`v'") (`m1') (`m2') (`m3') (`pval')
}
postclose `mem_size'

preserve
    use `t_size', clear
    di _newline "=== 2. COMPARAISON PAR TAILLE (MOYENNES PONDÉRÉES & WALD) ==="
    list, clean noobs
    export excel using "Table_Stats_Inde_2025.xlsx", ///
        sheet("2_Par_Taille") firstrow(variables) sheetreplace
restore

* ==============================================================================
* 4. TABLEAU 3 : VENTILATION PAR GRAND SECTEUR + TEST DE WALD
* ==============================================================================

tempname mem_sec
tempfile t_sec
postfile `mem_sec' str22(Variable) double(Manuf Services p_Wald) ///
    using `t_sec', replace

foreach v of local vars_comp {
    qui svy: mean `v', over(sector_ms_id)
    matrix b = e(b)
    local s1 = b[1,1]
    local s2 = b[1,2]

    qui test _b[c.`v'@1.sector_ms_id] = _b[c.`v'@2.sector_ms_id]
    local pval = r(p)

    post `mem_sec' ("`v'") (`s1') (`s2') (`pval')
}
postclose `mem_sec'

preserve
    use `t_sec', clear
    di _newline "=== 3. COMPARAISON PAR SECTEUR (MOYENNES PONDÉRÉES & WALD) ==="
    list, clean noobs
    export excel using "Table_Stats_Inde_2025.xlsx", ///
        sheet("3_Par_Secteur") firstrow(variables) sheetreplace
restore

* ==============================================================================
* 5. GRAPHIQUES DE SYNTHÈSE (FORMAT PDF POUR LATEX)
* ==============================================================================

* --- Figure 1 : Distribution de ln_LP selon la taille (densité pondérée) ---
twoway ///
    (kdensity ln_LP [aw=wt] if size == 1, lcolor(navy) lwidth(medthick)) ///
    (kdensity ln_LP [aw=wt] if size == 2, lcolor(cranberry) lwidth(medthick) lpattern(dash)) ///
    (kdensity ln_LP [aw=wt] if size == 3, lcolor(forest_green) lwidth(medthick) lpattern(shortdash)), ///
    title("Distribution de la productivité du travail selon la taille", ///
        size(medium) span margin(b=1.5)) ///
    subtitle("Inde (WBES 2025) — densités pondérées", ///
        size(small) span margin(b=2)) ///
    xtitle("Log productivité apparente du travail (ln_LP, USD 2009)", ///
        size(small) margin(t=2)) ///
    ytitle("Densité", size(small) margin(r=2)) ///
    xlabel(, labsize(small)) ///
    ylabel(, labsize(small) angle(0)) ///
    legend(order(1 "Petite (5-19)" 2 "Moyenne (20-99)" 3 "Grande (100+)") ///
        rows(1) position(6) size(small) region(lcolor(none)) span) ///
    graphregion(color(white) margin(medium)) ///
    plotregion(color(white) margin(small)) ///
    xsize(9) ysize(6) scale(0.85) ///
    name(fig1, replace)

graph export "Figures/fig1_densite_LP_taille.pdf", replace

* --- Figure 2 : Facteurs internes (% d'entreprises) selon la taille ---
preserve
    foreach v in formation etats_audites certif_qualite site_web exportateur {
        replace `v' = `v' * 100
    }

    graph bar (mean) formation etats_audites certif_qualite site_web exportateur [pw=wt], ///
        over(size, relabel(1 "Petite (5-19)" 2 "Moyenne (20-99)" 3 "Grande (100+)") ///
            gap(60) label(labsize(small))) ///
        bargap(12) ///
        bar(1, color(navy)) bar(2, color(steel)) bar(3, color(teal)) ///
        bar(4, color(dkorange)) bar(5, color(cranberry)) ///
        blabel(bar, position(outside) format(%4.1f) size(tiny) gap(1)) ///
        ytitle("Pourcentage d'entreprises (%)", size(small) margin(r=2)) ///
        ylabel(0(20)100, grid labsize(small) angle(0)) ///
        title("Capacités et gouvernance internes selon la taille", ///
            size(medium) span margin(b=1.5)) ///
        subtitle("Inde (WBES 2025) — moyennes pondérées", ///
            size(small) span margin(b=2)) ///
        legend(order(1 "Formation" 2 "Comptes audités" 3 "Certif. qualité" ///
            4 "Site web" 5 "Exportateur") ///
            rows(2) position(6) size(small) region(lcolor(none)) symxsize(5) span) ///
        graphregion(color(white) margin(medium)) ///
        plotregion(color(white) margin(t=6 b=1 l=2 r=2)) ///
        xsize(11) ysize(6.2) scale(0.85) ///
        name(fig2, replace)

    graph export "Figures/fig2_internes_taille.pdf", replace
restore

* --- Figure 3 : Contraintes externes et institutionnelles par grand secteur ---
preserve
    foreach v in coupure_elec credit_contraint obst_fin obst_corruption ///
        obst_fiscal obst_informel obst_crime {
        replace `v' = `v' * 100
    }

    graph hbar (mean) coupure_elec credit_contraint obst_fin obst_informel ///
        obst_corruption obst_crime obst_fiscal [pw=wt], ///
        over(sector_ms_id, relabel(1 "Manufacturier" 2 "Services") ///
            gap(60) label(labsize(small))) ///
        bargap(18) ///
        bar(1, color(navy)) bar(2, color(cranberry)) bar(3, color(dkorange)) ///
        bar(4, color(sienna)) bar(5, color(purple)) bar(6, color(gs6)) bar(7, color(teal)) ///
        blabel(bar, position(outside) format(%4.1f) size(vsmall) gap(1)) ///
        ytitle("Pourcentage d'entreprises exposées (%)", size(small) margin(t=2)) ///
        ylabel(0(10)40, grid labsize(small)) ///
        title("Contraintes de l'environnement des affaires par secteur", ///
            size(medium) span margin(b=1.5)) ///
        subtitle("Inde (WBES 2025) — moyennes pondérées", ///
            size(small) span margin(b=2)) ///
        legend(order(1 "Coupures élec." 2 "Crédit contraint" 3 "Obst. finance" ///
            4 "Obst. informel" 5 "Obst. corruption" 6 "Obst. crime" 7 "Obst. fiscal") ///
            rows(2) position(6) size(small) region(lcolor(none)) symxsize(4) span) ///
        graphregion(color(white) margin(medium)) ///
        plotregion(color(white) margin(r=10 l=2 t=2 b=2)) ///
        xsize(10) ysize(7.2) scale(0.85) ///
        name(fig3, replace)

    graph export "Figures/fig3_externes_secteur.pdf", replace
restore

* --- Figure 4 : Productivité moyenne pondérée par région (24 régions indiennes) ---
preserve
    qui svy: mean ln_LP
    matrix b_nat = e(b)
    local moy_nat = b_nat[1,1]

    collapse (mean) ln_LP [pw=wt], by(a2x)

    graph hbar (asis) ln_LP, ///
        over(a2x, sort(ln_LP) descending gap(35) label(labsize(vsmall))) ///
        exclude0 ///
        yline(`moy_nat', lcolor(cranberry) lpattern(dash) lwidth(medthick)) ///
        bar(1, color(navy*0.8)) ///
        ytitle("Log productivité moyenne pondérée (ln_LP)", size(small) margin(t=2)) ///
        ylabel(9(0.5)11.5, grid labsize(small)) ///
        title("Disparités régionales de productivité du travail en Inde", ///
            size(medium) span margin(b=1.5)) ///
        subtitle("Ligne rouge : moyenne nationale pondérée", ///
            size(small) span margin(b=2)) ///
        graphregion(color(white) margin(l=6 r=5 t=4 b=4)) ///
        plotregion(color(white) margin(r=4 l=2 t=2 b=2)) ///
        xsize(11) ysize(10) scale(0.80) ///
        name(fig4, replace)

    graph export "Figures/fig4_productivite_regions.pdf", replace
restore

log close