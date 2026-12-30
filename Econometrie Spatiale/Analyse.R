# ==============================================================================
# PROJET ECONOMETRIE SPATIALE - PANEL UE-27 (2012-2024)
# Réplication et extension de Kopczewska, Kudla & Walczyk (2017)
# ==============================================================================

# 0. Packages requis -----------------------------------------------------------
library(tidyverse)
library(readxl)
library(plm)
library(spdep)
library(spatialreg)
library(splm)


# 1. Chargement des données et des matrices W ----------------------------------
df_raw <- read_excel("data/processed/data_panel_ue27.xlsx") %>%
  arrange(iso2, year)

W_d     <- readRDS("data/processed/W_geo_inv_d.rds")
W_d2    <- readRDS("data/processed/W_geo_inv_d2.rds")
W_trade <- readRDS("data/processed/W_trade_bilat.rds")

# Vérification de la structure de panel
cat("Dimensions du panel :", nrow(df_raw), "lignes x", ncol(df_raw), "colonnes\n")
cat("Période :", min(df_raw$year), "-", max(df_raw$year), "\n")
cat("Nombre de pays :", n_distinct(df_raw$iso2), "\n")

pdata_check <- pdata.frame(df_raw, index = c("iso2", "year"))
cat("Panel équilibré (is.pbalanced) :", is.pbalanced(pdata_check), "\n\n")


# 2. Audit et conversion des matrices de pondération W -------------------------
verifier_W <- function(W, nom, iso_panel) {
  cat("--- Vérification :", nom, "---\n")
  cat("Dimensions :", nrow(W), "x", ncol(W), "\n")
  cat("Alignement strict des iso2 :", identical(rownames(W), iso_panel) && identical(colnames(W), iso_panel), "\n")
  cat("Diagonale nulle :", all(abs(diag(W)) < 1e-12), "\n")
  cat("Somme des lignes = 1 (tolérance 1e-12) :", all(abs(rowSums(W) - 1) < 1e-12), "\n\n")
}

iso_panel <- sort(unique(df_raw$iso2))

verifier_W(W_d, "W_geo_inv_d", iso_panel)
verifier_W(W_d2, "W_geo_inv_d2", iso_panel)
verifier_W(W_trade, "W_trade_bilat", iso_panel)

# Conversion en objets listw pour spdep / splm
lw_d     <- mat2listw(W_d, style = "W")
lw_d2    <- mat2listw(W_d2, style = "W")
lw_trade <- mat2listw(W_trade, style = "W")


# 3. Audit complet des valeurs manquantes (NA) ---------------------------------
na_bilan <- df_raw %>%
  summarise(across(everything(), ~ sum(is.na(.)))) %>%
  pivot_longer(everything(), names_to = "variable", values_to = "nb_na") %>%
  filter(nb_na > 0)

print(na_bilan)

# Détail des NA par pays/année si présents
if (nrow(na_bilan) > 0) {
  cat("\nDétail des observations contenant des NA :\n")
  df_raw %>%
    filter(if_any(everything(), is.na)) %>%
    select(iso2, year, any_of(na_bilan$variable)) %>%
    print(n = 50)
}

# ==============================================================================
# BLOC 2 : ANALYSE EXPLORATOIRE (ESDA) & TESTS I DE MORAN
# ==============================================================================

# 2.1 Statistiques descriptives des variables principales ----------------------
vars_desc <- c(
  "gdp_growth", "viirs_growth", "gdp_rel_eu",
  "tauCAP", "tauWORK", "tauCONS",
  "d_tauCAP", "d_tauWORK", "d_tauCONS",
  "unemployment", "invest2gdp", "openness",
  "grossdebt2gdp", "netlend2gdp", "bondrate"
)

stats_desc <- df_raw %>%
  select(all_of(vars_desc)) %>%
  pivot_longer(everything(), names_to = "variable", values_to = "val") %>%
  group_by(variable) %>%
  summarise(
    n       = sum(!is.na(val)),
    moyenne = round(mean(val, na.rm = TRUE), 3),
    ecart_t = round(sd(val, na.rm = TRUE), 3),
    min     = round(min(val, na.rm = TRUE), 3),
    max     = round(max(val, na.rm = TRUE), 3),
    .groups = "drop"
  )

print(stats_desc, n = 20)

# Corrélation PIB vs Luminosité nocturne VIIRS (en croissance et en niveau relatif)
cor_test_viirs <- cor.test(df_raw$gdp_growth, df_raw$viirs_growth, use = "complete.obs")
cat(
  "\nCorrélation gdp_growth vs viirs_growth : r =",
  round(cor_test_viirs$estimate, 4),
  "| p-value =", signif(cor_test_viirs$p.value, 4), "\n\n"
)


# 2.2 Fonction de calcul du I de Moran année par année -------------------------
moran_par_annee <- function(df, var_name, lw, nom_W) {
  annees <- sort(unique(df$year))
  
  map_dfr(annees, function(yr) {
    sub <- df %>%
      filter(year == yr) %>%
      arrange(iso2)
    x <- sub[[var_name]]
    
    # Ignorer l'année si tout est NA (ex: viirs_growth en 2012) ou variance nulle
    if (all(is.na(x)) || sd(x, na.rm = TRUE) == 0) return(NULL)
    
    # Si quelques NA (ex: bondrate), on adapte le listw sur les pays non-NA
    if (any(is.na(x))) {
      keep <- !is.na(x)
      if (sum(keep) < 10) return(NULL)
      lw_sub <- subset(lw, subset = keep)
      res <- moran.test(x[keep], lw_sub, zero.policy = TRUE)
    } else {
      res <- moran.test(x, lw, zero.policy = TRUE)
    }
    
    tibble(
      variable = var_name,
      matrice  = nom_W,
      year     = yr,
      moran_I  = round(unname(res$estimate["Moran I statistic"]), 4),
      p_value  = round(res$p.value, 4),
      signif   = case_when(
        res$p.value < 0.01 ~ "***",
        res$p.value < 0.05 ~ "**",
        res$p.value < 0.10 ~ "*",
        TRUE               ~ ""
      )
    )
  })
}

# Variables à tester en ESDA
vars_moran <- c(
  "gdp_growth", "viirs_growth", "gdp_rel_eu",
  "tauCAP", "tauWORK", "tauCONS",
  "unemployment", "openness"
)

# Lancement sur les 3 matrices W
res_moran <- bind_rows(
  map_dfr(vars_moran, ~ moran_par_annee(df_raw, .x, lw_d2, "W_inv_d2")),
  map_dfr(vars_moran, ~ moran_par_annee(df_raw, .x, lw_d, "W_inv_d")),
  map_dfr(vars_moran, ~ moran_par_annee(df_raw, .x, lw_trade, "W_trade"))
)

# Résumé du nombre d'années significatives (p < 0.10) par variable et matrice
synthese_moran <- res_moran %>%
  group_by(variable, matrice) %>%
  summarise(
    annees_testees = n(),
    annees_signif  = sum(p_value < 0.10),
    I_moyen        = round(mean(moran_I), 3),
    I_min          = round(min(moran_I), 3),
    I_max          = round(max(moran_I), 3),
    .groups        = "drop"
  )

print(synthese_moran, n = 30)


# 2.3 Diagrammes de Moran sur moyenne de période (2012-2024) -------------------
df_moy <- df_raw %>%
  group_by(iso2) %>%
  summarise(
    gdp_growth_moy = mean(gdp_growth, na.rm = TRUE),
    tauCAP_moy     = mean(tauCAP, na.rm = TRUE),
    .groups        = "drop"
  ) %>%
  arrange(iso2)

par(mfrow = c(1, 2))
moran.plot(
  df_moy$gdp_growth_moy, lw_d2,
  labels = df_moy$iso2,
  main   = "Moran : Croissance PIB (moy. 2012-2024)",
  xlab   = "Croissance PIB (%)",
  ylab   = "Lag spatial (W_inv_d2)"
)
moran.plot(
  df_moy$tauCAP_moy, lw_d2,
  labels = df_moy$iso2,
  main   = "Moran : Taux implicite Capital (moy. 2012-2024)",
  xlab   = "tauCAP (%)",
  ylab   = "Lag spatial (W_inv_d2)"
)
par(mfrow = c(1, 1))


# 1. Chargement des données et des matrices W ----------------------------------
df_raw <- read_excel("data/processed/data_panel_ue27.xlsx") %>%
  arrange(iso2, year)

W_d     <- readRDS("data/processed/W_geo_inv_d.rds")
W_d2    <- readRDS("data/processed/W_geo_inv_d2.rds")
W_trade <- readRDS("data/processed/W_trade_bilat.rds")

# Vérification de la structure de panel
cat("Dimensions du panel :", nrow(df_raw), "lignes x", ncol(df_raw), "colonnes\n")
cat("Période :", min(df_raw$year), "-", max(df_raw$year), "\n")
cat("Nombre de pays :", n_distinct(df_raw$iso2), "\n")

pdata_check <- pdata.frame(df_raw, index = c("iso2", "year"))
cat("Panel équilibré (is.pbalanced) :", is.pbalanced(pdata_check), "\n\n")


# 2. Audit et conversion des matrices de pondération W -------------------------
verifier_W <- function(W, nom, iso_panel) {
  cat("--- Vérification :", nom, "---\n")
  cat("Dimensions :", nrow(W), "x", ncol(W), "\n")
  cat("Alignement strict des iso2 :", identical(rownames(W), iso_panel) && identical(colnames(W), iso_panel), "\n")
  cat("Diagonale nulle :", all(abs(diag(W)) < 1e-12), "\n")
  cat("Somme des lignes = 1 (tolérance 1e-12) :", all(abs(rowSums(W) - 1) < 1e-12), "\n\n")
}

iso_panel <- sort(unique(df_raw$iso2))

verifier_W(W_d, "W_geo_inv_d", iso_panel)
verifier_W(W_d2, "W_geo_inv_d2", iso_panel)
verifier_W(W_trade, "W_trade_bilat", iso_panel)

# Conversion en objets listw pour spdep / splm
lw_d     <- mat2listw(W_d, style = "W")
lw_d2    <- mat2listw(W_d2, style = "W")
lw_trade <- mat2listw(W_trade, style = "W")


# 3. Audit complet des valeurs manquantes (NA) ---------------------------------
na_bilan <- df_raw %>%
  summarise(across(everything(), ~ sum(is.na(.)))) %>%
  pivot_longer(everything(), names_to = "variable", values_to = "nb_na") %>%
  filter(nb_na > 0)

print(na_bilan)

# Détail des NA par pays/année si présents
if (nrow(na_bilan) > 0) {
  cat("\nDétail des observations contenant des NA :\n")
  df_raw %>%
    filter(if_any(everything(), is.na)) %>%
    select(iso2, year, any_of(na_bilan$variable)) %>%
    print(n = 50)
}

# ==============================================================================
# BLOC 2 : ANALYSE EXPLORATOIRE (ESDA) & TESTS I DE MORAN
# ==============================================================================

# 2.1 Statistiques descriptives des variables principales ----------------------
vars_desc <- c(
  "gdp_growth", "viirs_growth", "gdp_rel_eu",
  "tauCAP", "tauWORK", "tauCONS",
  "d_tauCAP", "d_tauWORK", "d_tauCONS",
  "unemployment", "invest2gdp", "openness",
  "grossdebt2gdp", "netlend2gdp", "bondrate"
)

stats_desc <- df_raw %>%
  select(all_of(vars_desc)) %>%
  pivot_longer(everything(), names_to = "variable", values_to = "val") %>%
  group_by(variable) %>%
  summarise(
    n       = sum(!is.na(val)),
    moyenne = round(mean(val, na.rm = TRUE), 3),
    ecart_t = round(sd(val, na.rm = TRUE), 3),
    min     = round(min(val, na.rm = TRUE), 3),
    max     = round(max(val, na.rm = TRUE), 3),
    .groups = "drop"
  )

print(stats_desc, n = 20)

# Corrélation PIB vs Luminosité nocturne VIIRS (en croissance et en niveau relatif)
cor_test_viirs <- cor.test(df_raw$gdp_growth, df_raw$viirs_growth, use = "complete.obs")
cat(
  "\nCorrélation gdp_growth vs viirs_growth : r =",
  round(cor_test_viirs$estimate, 4),
  "| p-value =", signif(cor_test_viirs$p.value, 4), "\n\n"
)


# 2.2 Fonction de calcul du I de Moran année par année -------------------------
moran_par_annee <- function(df, var_name, lw, nom_W) {
  annees <- sort(unique(df$year))
  
  map_dfr(annees, function(yr) {
    sub <- df %>%
      filter(year == yr) %>%
      arrange(iso2)
    x <- sub[[var_name]]
    
    # Ignorer l'année si tout est NA (ex: viirs_growth en 2012) ou variance nulle
    if (all(is.na(x)) || sd(x, na.rm = TRUE) == 0) return(NULL)
    
    # Si quelques NA (ex: bondrate), on adapte le listw sur les pays non-NA
    if (any(is.na(x))) {
      keep <- !is.na(x)
      if (sum(keep) < 10) return(NULL)
      lw_sub <- subset(lw, subset = keep)
      res <- moran.test(x[keep], lw_sub, zero.policy = TRUE)
    } else {
      res <- moran.test(x, lw, zero.policy = TRUE)
    }
    
    tibble(
      variable = var_name,
      matrice  = nom_W,
      year     = yr,
      moran_I  = round(unname(res$estimate["Moran I statistic"]), 4),
      p_value  = round(res$p.value, 4),
      signif   = case_when(
        res$p.value < 0.01 ~ "***",
        res$p.value < 0.05 ~ "**",
        res$p.value < 0.10 ~ "*",
        TRUE               ~ ""
      )
    )
  })
}

# Variables à tester en ESDA
vars_moran <- c(
  "gdp_growth", "viirs_growth", "gdp_rel_eu",
  "tauCAP", "tauWORK", "tauCONS",
  "unemployment", "openness"
)

# Lancement sur les 3 matrices W
res_moran <- bind_rows(
  map_dfr(vars_moran, ~ moran_par_annee(df_raw, .x, lw_d2, "W_inv_d2")),
  map_dfr(vars_moran, ~ moran_par_annee(df_raw, .x, lw_d, "W_inv_d")),
  map_dfr(vars_moran, ~ moran_par_annee(df_raw, .x, lw_trade, "W_trade"))
)

# Résumé du nombre d'années significatives (p < 0.10) par variable et matrice
synthese_moran <- res_moran %>%
  group_by(variable, matrice) %>%
  summarise(
    annees_testees = n(),
    annees_signif  = sum(p_value < 0.10),
    I_moyen        = round(mean(moran_I), 3),
    I_min          = round(min(moran_I), 3),
    I_max          = round(max(moran_I), 3),
    .groups        = "drop"
  )

print(synthese_moran, n = 30)


# 2.3 Diagrammes de Moran sur moyenne de période (2012-2024) -------------------
df_moy <- df_raw %>%
  group_by(iso2) %>%
  summarise(
    gdp_growth_moy = mean(gdp_growth, na.rm = TRUE),
    tauCAP_moy     = mean(tauCAP, na.rm = TRUE),
    .groups        = "drop"
  ) %>%
  arrange(iso2)

par(mfrow = c(1, 2))
moran.plot(
  df_moy$gdp_growth_moy, lw_d2,
  labels = df_moy$iso2,
  main   = "Moran : Croissance PIB (moy. 2012-2024)",
  xlab   = "Croissance PIB (%)",
  ylab   = "Lag spatial (W_inv_d2)"
)
moran.plot(
  df_moy$tauCAP_moy, lw_d2,
  labels = df_moy$iso2,
  main   = "Moran : Taux implicite Capital (moy. 2012-2024)",
  xlab   = "tauCAP (%)",
  ylab   = "Lag spatial (W_inv_d2)"
)
par(mfrow = c(1, 1))


# ==============================================================================
# BLOC 3 : PANEL D'ESTIMATION (2014-2024), LAG SPATIAUX (WX) & MCO DE REFERENCE
# ==============================================================================

# 3.1 Harmonisation des unités (% et points de %) + Fenêtre sans NA (2014-2024) -
df_est <- df_raw %>%
  filter(year >= 2014) %>%
  arrange(iso2, year) %>%
  mutate(
    # Mise en % pour homogénéité avec tauCONS et gdp_growth
    tauCAP           = tauCAP * 100,
    tauWORK          = tauWORK * 100,
    d_tauCAP         = d_tauCAP * 100,
    d_tauWORK        = d_tauWORK * 100,
    lag_tauCAP       = lag_tauCAP * 100,
    lag_tauWORK      = lag_tauWORK * 100,
    lag_d_tauCAP     = lag_d_tauCAP * 100,
    lag_d_tauWORK    = lag_d_tauWORK * 100,
    viirs_growth_pct = viirs_growth * 100
  )

# Vérification stricte : 0 NA sur le panel principal (hors bondrate)
vars_modele_principal <- c(
  "gdp_growth", "lag_gdp_growth", "gdp_rel_eu",
  "tauCAP", "tauWORK", "tauCONS",
  "d_tauCAP", "d_tauWORK", "d_tauCONS",
  "unemployment", "invest2gdp", "openness",
  "grossdebt2gdp", "netlend2gdp",
  "eurozone", "covid_shock", "viirs_growth_pct"
)

na_check <- sum(is.na(df_est[, vars_modele_principal]))
cat("Nombre total de NA dans le panel d'estimation (2014-2024) :", na_check, "\n")
cat("Dimensions df_est :", nrow(df_est), "lignes (27 pays x 11 ans)\n\n")


# 3.2 Fonction de calcul propre des retards spatiaux WX par année -------------
ajouter_WX <- function(df, W, vars_x, suffixe = "_W") {
  annees <- sort(unique(df$year))
  df_out <- df
  
  for (v in vars_x) {
    col_wx <- paste0(v, suffixe)
    df_out[[col_wx]] <- NA_real_
    
    for (yr in annees) {
      idx <- which(df_out$year == yr)
      # df_out est trié par iso2 à l'intérieur de chaque année
      sub_iso <- df_out$iso2[idx]
      stopifnot(identical(sub_iso, rownames(W)))
      df_out[[col_wx]][idx] <- as.numeric(W %*% df_out[[v]][idx])
    }
  }
  return(df_out)
}

# Variables explicatives dont on calcule le lag spatial WX
vars_X <- c(
  "gdp_rel_eu",
  "tauCAP", "tauWORK", "tauCONS",
  "d_tauCAP", "d_tauWORK", "d_tauCONS",
  "unemployment", "invest2gdp", "openness",
  "grossdebt2gdp", "netlend2gdp", "eurozone"
)

# Note : on ne lagge pas spatialement covid_shock car c'est une indicatrice temporelle uniforme (W * 1 = 1)
df_est_d2    <- ajouter_WX(df_est, W_d2, vars_X, suffixe = "_W")
df_est_d     <- ajouter_WX(df_est, W_d, vars_X, suffixe = "_W")
df_est_trade <- ajouter_WX(df_est, W_trade, vars_X, suffixe = "_W")

# Conversion en pdata.frame pour splm / plm
pdf_d2    <- pdata.frame(df_est_d2, index = c("iso2", "year"))
pdf_d     <- pdata.frame(df_est_d, index = c("iso2", "year"))
pdf_trade <- pdata.frame(df_est_trade, index = c("iso2", "year"))


# 3.3 Modèle aspatial de référence (MCO pooled & FE) ---------------------------
form_aspatial <- gdp_growth ~ lag_gdp_growth + gdp_rel_eu +
  tauCAP + tauWORK + tauCONS +
  d_tauCAP + d_tauWORK + d_tauCONS +
  unemployment + invest2gdp + openness +
  grossdebt2gdp + netlend2gdp +
  eurozone + covid_shock

mco_pooled  <- plm(form_aspatial, data = pdf_d2, model = "pooling")
mco_twoways <- plm(form_aspatial, data = pdf_d2, model = "within", effect = "twoways")

cat("=== MODELE DE REFERENCE MCO (POOLED) ===\n")
print(summary(mco_pooled))

# Test de dépendance spatiale sur les résidus des MCO (I de Moran année par année)
df_est_d2$res_mco <- as.numeric(residuals(mco_pooled))
moran_res_mco     <- moran_par_annee(df_est_d2, "res_mco", lw_d2, "W_inv_d2")

cat("\n=== I DE MORAN SUR RESIDUS MCO POOLED (W_inv_d2) ===\n")
print(moran_res_mco)



# ==============================================================================
# BLOC 4 : STRATEGIE "DU GENERAL AU SPECIFIQUE" (METHODE DE L'ARTICLE)
# ==============================================================================

# 4.1 Formules GNS (avec WX) et sans WX ----------------------------------------

# Formule complète avec WX (hors covid_shock pour twoways FE)
form_gns_notime <- gdp_growth ~ lag_gdp_growth + gdp_rel_eu +
  tauCAP + tauWORK + tauCONS +
  d_tauCAP + d_tauWORK + d_tauCONS +
  unemployment + invest2gdp + openness +
  grossdebt2gdp + netlend2gdp + eurozone +
  gdp_rel_eu_W +
  tauCAP_W + tauWORK_W + tauCONS_W +
  d_tauCAP_W + d_tauWORK_W + d_tauCONS_W +
  unemployment_W + invest2gdp_W + openness_W +
  grossdebt2gdp_W + netlend2gdp_W + eurozone_W

# Formule complète avec WX + covid_shock (pour individual FE, random, pooling)
form_gns_full <- update(form_gns_notime, . ~ . + covid_shock)

# Formule sans WX (pour tester SAC/SAR/SEM si nécessaire)
form_nowx_full <- form_aspatial


# 4.2 ROUND 1 : Sélection des effets spécifiques sur le modèle GNS (Manski) ----
cat("=== ROUND 1 : GNS (Manski) selon les effets spécifiques (W_inv_d2) ===\n")

gns_twoways <- spml(
  form_gns_notime, data = pdf_d2, listw = lw_d2,
  model = "within", effect = "twoways", lag = TRUE, spatial.error = "b"
)

gns_indiv <- spml(
  form_gns_full, data = pdf_d2, listw = lw_d2,
  model = "within", effect = "individual", lag = TRUE, spatial.error = "b"
)

gns_random <- spml(
  form_gns_full, data = pdf_d2, listw = lw_d2,
  model = "random", effect = "individual", lag = TRUE, spatial.error = "b"
)

gns_pooled <- spml(
  form_gns_full, data = pdf_d2, listw = lw_d2,
  model = "pooling", lag = TRUE, spatial.error = "b"
)

# Fonction d'extraction des diagnostics (LogLik et paramètres spatiaux rho / lambda)
# Note : dans splm, 'lambda' est le coef de Wy (rho dans l'article)
#        et 'rho' est l'erreur spatiale Wu (lambda dans l'article)
extraire_diag <- function(mod, nom) {
  s     <- summary(mod)
  coefs <- s$CoefTable
  
  rho_val <- if ("lambda" %in% rownames(coefs)) coefs["lambda", ] else c(NA, NA, NA, NA)
  err_val <- if ("rho" %in% rownames(coefs))    coefs["rho", ]    else c(NA, NA, NA, NA)
  
  tibble(
    modele   = nom,
    LogLik   = round(as.numeric(mod$logLik), 2),
    rho_Wy   = round(rho_val[1], 4),
    p_rho_Wy = round(rho_val[4], 4),
    lambda_Wu = round(err_val[1], 4),
    p_lambda  = round(err_val[4], 4)
  )
}

tab_round1 <- bind_rows(
  extraire_diag(gns_twoways, "1. GNS Twoways FE"),
  extraire_diag(gns_indiv,   "2a. GNS Individual FE"),
  extraire_diag(gns_random,  "2b. GNS Random Effects"),
  extraire_diag(gns_pooled,  "3. GNS Pooled")
)

print(tab_round1)

# Test de Hausman spatial (Individual FE vs Random)
cat("\nTest de Hausman spatial (FE vs RE) :\n")
print(sphtest(gns_indiv, gns_random))


# 4.3 ROUND 2 : Réduction des composantes spatiales (Pooled & Twoways) ---------
cat("\n=== ROUND 2 : Réduction spatiale (SDEM vs SDM vs SAC) ===\n")

# Sur structure Pooled
sdem_pooled <- spml(
  form_gns_full, data = pdf_d2, listw = lw_d2,
  model = "pooling", lag = FALSE, spatial.error = "b"
)

sdm_pooled <- spml(
  form_gns_full, data = pdf_d2, listw = lw_d2,
  model = "pooling", lag = TRUE, spatial.error = "none"
)

sac_pooled <- spml(
  form_nowx_full, data = pdf_d2, listw = lw_d2,
  model = "pooling", lag = TRUE, spatial.error = "b"
)

# Cross-checking sur structure Twoways FE (comme recommandé dans l'article)
sdem_twoways <- spml(
  form_gns_notime, data = pdf_d2, listw = lw_d2,
  model = "within", effect = "twoways", lag = FALSE, spatial.error = "b"
)

sdm_twoways <- spml(
  form_gns_notime, data = pdf_d2, listw = lw_d2,
  model = "within", effect = "twoways", lag = TRUE, spatial.error = "none"
)

tab_round2 <- bind_rows(
  extraire_diag(gns_pooled,   "Pooled GNS (Wy+WX+Wu)"),
  extraire_diag(sdem_pooled,  "Pooled SDEM (WX+Wu)"),
  extraire_diag(sdm_pooled,   "Pooled SDM (Wy+WX)"),
  extraire_diag(sac_pooled,   "Pooled SAC (Wy+Wu)"),
  extraire_diag(gns_twoways,  "Twoways GNS (Wy+WX+Wu)"),
  extraire_diag(sdem_twoways, "Twoways SDEM (WX+Wu)"),
  extraire_diag(sdm_twoways,  "Twoways SDM (Wy+WX)")
)

print(tab_round2)


# 4.4 ROUND 5 : Test Baltagi ("b") vs Kapoor ("kkp") sur SDEM ------------------
cat("\n=== ROUND 5 : Baltagi ('b') vs Kapoor ('kkp') ===\n")

sdem_pooled_kkp <- spml(
  form_gns_full, data = pdf_d2, listw = lw_d2,
  model = "pooling", lag = FALSE, spatial.error = "kkp"
)

sdem_twoways_kkp <- spml(
  form_gns_notime, data = pdf_d2, listw = lw_d2,
  model = "within", effect = "twoways", lag = FALSE, spatial.error = "kkp"
)

print(bind_rows(
  extraire_diag(sdem_pooled,      "Pooled SDEM (Baltagi)"),
  extraire_diag(sdem_pooled_kkp,  "Pooled SDEM (Kapoor)"),
  extraire_diag(sdem_twoways,     "Twoways SDEM (Baltagi)"),
  extraire_diag(sdem_twoways_kkp, "Twoways SDEM (Kapoor)")
))




# Fonction d'extraction robuste adaptée aux différentes structures de splm
extraire_diag_v2 <- function(mod, nom) {
  s <- summary(mod)
  
  # Récupérer LogLik (peut être dans logLik ou ll selon spfeml / spreml)
  ll <- mod$logLik
  if (is.null(ll) || length(ll) == 0) ll <- mod$ll
  if (is.null(ll) || length(ll) == 0) ll <- NA_real_
  
  # Rassembler toutes les tables de coefficients possibles
  tables        <- list(s$ARCoefTable, s$ErrCompTable, s$CoefTable)
  toutes_lignes <- do.call(rbind, tables[!sapply(tables, is.null)])
  
  # Dans splm : "lambda" = coef de Wy (rho_Wy) ; "rho" = coef de Wu (lambda_Wu)
  rho_est <- if ("lambda" %in% rownames(toutes_lignes)) toutes_lignes["lambda", 1] else NA_real_
  rho_p   <- if ("lambda" %in% rownames(toutes_lignes)) toutes_lignes["lambda", 4] else NA_real_
  lam_est <- if ("rho" %in% rownames(toutes_lignes))    toutes_lignes["rho", 1]    else NA_real_
  lam_p   <- if ("rho" %in% rownames(toutes_lignes))    toutes_lignes["rho", 4]    else NA_real_
  
  tibble(
    modele    = nom,
    LogLik    = round(as.numeric(ll)[1], 2),
    rho_Wy    = round(as.numeric(rho_est), 4),
    p_rho_Wy  = round(as.numeric(rho_p), 4),
    lambda_Wu = round(as.numeric(lam_est), 4),
    p_lambda  = round(as.numeric(lam_p), 4)
  )
}

# Récapitulatif complet Round 1 & 2 --------------------------------------------
cat("=== RECAPITULATIF COMPLET ROUND 1 & 2 ===\n")

tab_complet <- bind_rows(
  extraire_diag_v2(gns_twoways,  "1. Twoways GNS (Wy+WX+Wu)"),
  extraire_diag_v2(gns_indiv,    "2a. Individual GNS (Wy+WX+Wu)"),
  extraire_diag_v2(gns_random,   "2b. Random GNS (Wy+WX+Wu)"),
  extraire_diag_v2(gns_pooled,   "3. Pooled GNS (Wy+WX+Wu)"),
  extraire_diag_v2(sdem_pooled,  "4a. Pooled SDEM (WX+Wu)"),
  extraire_diag_v2(sdm_pooled,   "4b. Pooled SDM (Wy+WX)"),
  extraire_diag_v2(sac_pooled,   "4c. Pooled SAC (Wy+Wu)"),
  extraire_diag_v2(sdem_twoways, "5a. Twoways SDEM (WX+Wu)"),
  extraire_diag_v2(sdm_twoways,  "5b. Twoways SDM (Wy+WX)")
)

print(tab_complet, n = 15)





# 4.5 Arbitrage Random SDM vs Pooled SDM ---------------------------------------
sdm_random <- spml(
  form_gns_full, data = pdf_d2, listw = lw_d2,
  model = "random", effect = "individual", lag = TRUE, spatial.error = "none"
)

cat("=== COMPARAISON POOLED SDM vs RANDOM SDM ===\n")
print(bind_rows(
  extraire_diag_v2(sdm_pooled, "Pooled SDM (Wy+WX)"),
  extraire_diag_v2(sdm_random, "Random SDM (Wy+WX)")
))

cat("\n=== SUMMARY POOLED SDM ===\n")
print(summary(sdm_pooled))

# 4.6 Diagnostic I de Moran sur les résidus du Pooled SDM ----------------------
df_est_d2$res_sdm <- as.numeric(residuals(sdm_pooled))
moran_res_sdm     <- moran_par_annee(df_est_d2, "res_sdm", lw_d2, "W_inv_d2")

cat("\n=== I DE MORAN SUR RESIDUS POOLED SDM (W_inv_d2) ===\n")
print(moran_res_sdm)

# ==============================================================================
# ROUND 4 : ARBITRAGE RANDOM/POOLED, EPURATION & EFFETS DIRECTS/INDIRECTS
# ==============================================================================

# 4.7 Inspection du Random SDM -------------------------------------------------
cat("=== SUMMARY RANDOM SDM ===\n")
print(summary(sdm_random))


# 4.8 Modèle SDM épuré ---------------------------------------------------------
# Règle de l'article : conservation des variables fiscales, de convergence/dynamique
# et des contrôles où X ou WX est significatif
form_sdm_epure <- gdp_growth ~ lag_gdp_growth + gdp_rel_eu +
  tauCAP + tauWORK + tauCONS +
  d_tauCAP + d_tauWORK + d_tauCONS +
  openness + netlend2gdp + covid_shock +
  gdp_rel_eu_W +
  tauCAP_W + tauWORK_W + tauCONS_W +
  d_tauCAP_W + d_tauWORK_W + d_tauCONS_W +
  openness_W + netlend2gdp_W

sdm_epure_pooled <- spml(
  form_sdm_epure, data = pdf_d2, listw = lw_d2,
  model = "pooling", lag = TRUE, spatial.error = "none"
)

sdm_epure_random <- spml(
  form_sdm_epure, data = pdf_d2, listw = lw_d2,
  model = "random", effect = "individual", lag = TRUE, spatial.error = "none"
)

cat("\n=== COMPARAISON MODELE COMPLET vs EPURE ===\n")
print(bind_rows(
  extraire_diag_v2(sdm_pooled,       "Pooled SDM complet"),
  extraire_diag_v2(sdm_epure_pooled, "Pooled SDM épuré"),
  extraire_diag_v2(sdm_random,       "Random SDM complet"),
  extraire_diag_v2(sdm_epure_random, "Random SDM épuré")
))


# 4.9 Calcul exact des effets Direct, Indirect et Total (LeSage & Pace) --------
calculer_impacts_sdm <- function(mod, W, vars_base) {
  s     <- summary(mod)
  coefs <- s$CoefTable
  
  # Récupérer rho (nommé "lambda" dans splm)
  tables <- list(s$ARCoefTable, s$ErrCompTable, s$CoefTable)
  toutes <- do.call(rbind, tables[!sapply(tables, is.null)])
  rho    <- as.numeric(toutes["lambda", 1])
  
  N     <- nrow(W)
  I_N   <- diag(N)
  A_inv <- solve(I_N - rho * W)
  
  map_dfr(vars_base, function(v) {
    beta  <- if (v %in% rownames(coefs))   as.numeric(coefs[v, 1])   else 0
    v_w   <- paste0(v, "_W")
    theta <- if (v_w %in% rownames(coefs)) as.numeric(coefs[v_w, 1]) else 0
    
    S_k      <- A_inv %*% (beta * I_N + theta * W)
    direct   <- mean(diag(S_k))
    total    <- mean(rowSums(S_k))
    indirect <- total - direct
    
    tibble(
      variable       = v,
      beta           = round(beta, 4),
      theta_W        = round(theta, 4),
      Effet_Direct   = round(direct, 4),
      Effet_Indirect = round(indirect, 4),
      Effet_Total    = round(total, 4),
      Ratio_Ind_Dir  = ifelse(abs(direct) > 1e-6, round(abs(indirect / direct), 2), NA_real_)
    )
  })
}

vars_impacts <- c(
  "gdp_rel_eu",
  "tauCAP", "tauWORK", "tauCONS",
  "d_tauCAP", "d_tauWORK", "d_tauCONS",
  "openness", "netlend2gdp"
)

cat("\n=== EFFETS DIRECTS, INDIRECTS ET TOTAUX (POOLED SDM EPURE, W_inv_d2) ===\n")
impacts_d2 <- calculer_impacts_sdm(sdm_epure_pooled, W_d2, vars_impacts)
print(impacts_d2)


# ==============================================================================
# BLOC 5 : DOUBLE DEPASSEMENT (W_trade & ROBUSTESSE SATELLITAIRE VIIRS)
# ==============================================================================

# 5.1 Rappel du modèle retenu (Random SDM épuré sur W_inv_d2) : impacts & résidus
cat("=== 5.1 IMPACTS DU MODELE RETENU : RANDOM SDM EPURE (W_inv_d2) ===\n")
print(summary(sdm_epure_random))

impacts_rand_d2 <- calculer_impacts_sdm(sdm_epure_random, W_d2, vars_impacts)
print(impacts_rand_d2)

df_est_d2$res_sdm_rand <- as.numeric(residuals(sdm_epure_random))
cat("\n=== I DE MORAN SUR RESIDUS RANDOM SDM EPURE (W_inv_d2) ===\n")
print(moran_par_annee(df_est_d2, "res_sdm_rand", lw_d2, "W_inv_d2"))

# 5.2 DEPASSEMENT 1 : Comparaison W_inv_d2 vs W_inv_d vs W_trade ---------------
sdm_epure_d <- spml(
  form_sdm_epure, data = pdf_d, listw = lw_d,
  model = "random", effect = "individual", lag = TRUE, spatial.error = "none"
)

sdm_epure_trade <- spml(
  form_sdm_epure, data = pdf_trade, listw = lw_trade,
  model = "random", effect = "individual", lag = TRUE, spatial.error = "none"
)

cat("\n=== 5.2 COMPARAISON DES 3 MATRICES W (RANDOM SDM EPURE) ===\n")
print(bind_rows(
  extraire_diag_v2(sdm_epure_random, "1. W_inv_d2 (Géo locale+globale)"),
  extraire_diag_v2(sdm_epure_d,      "2. W_inv_d (Géo globale)"),
  extraire_diag_v2(sdm_epure_trade,  "3. W_trade (Commerce bilatéral)")
))

cat("\n=== IMPACTS SOUS W_inv_d ===\n")
print(calculer_impacts_sdm(sdm_epure_d, W_d, vars_impacts))

cat("\n=== IMPACTS SOUS W_trade (MATRICE COMMERCIALE) ===\n")
print(calculer_impacts_sdm(sdm_epure_trade, W_trade, vars_impacts))

# 5.3 DEPASSEMENT 2 : Robustesse par données satellitaires (viirs_growth_pct) --
# Remplacement de gdp_growth par viirs_growth_pct (sans lag_gdp_growth pour tester
# la réaction contemporaine pure de l'activité lumineuse à la fiscalité)
form_viirs <- viirs_growth_pct ~ gdp_rel_eu +
  tauCAP + tauWORK + tauCONS +
  d_tauCAP + d_tauWORK + d_tauCONS +
  openness + netlend2gdp + covid_shock +
  gdp_rel_eu_W +
  tauCAP_W + tauWORK_W + tauCONS_W +
  d_tauCAP_W + d_tauWORK_W + d_tauCONS_W +
  openness_W + netlend2gdp_W

sdm_viirs_d2 <- spml(
  form_viirs, data = pdf_d2, listw = lw_d2,
  model = "random", effect = "individual", lag = TRUE, spatial.error = "none"
)

sdm_viirs_trade <- spml(
  form_viirs, data = pdf_trade, listw = lw_trade,
  model = "random", effect = "individual", lag = TRUE, spatial.error = "none"
)

cat("\n=== 5.3 ROBUSTESSE SATELLITAIRE (VIIRS) : W_inv_d2 vs W_trade ===\n")
print(bind_rows(
  extraire_diag_v2(sdm_viirs_d2,    "VIIRS - Random SDM (W_inv_d2)"),
  extraire_diag_v2(sdm_viirs_trade, "VIIRS - Random SDM (W_trade)")
))

cat("\n=== SUMMARY VIIRS (W_inv_d2) ===\n")
print(summary(sdm_viirs_d2))



# ==============================================================================
# BLOC 5.4 : ROBUSTESSE ENDOGENEITE (RETARDS FISCAUX) & BONDRATE (UE-26)
# ==============================================================================

# A. Test d'endogénéité : remplacement des taux fiscaux par leurs retards (t-1) -
vars_lag_fisc <- c(
  "lag_tauCAP", "lag_tauWORK", "lag_tauCONS",
  "lag_d_tauCAP", "lag_d_tauWORK", "lag_d_tauCONS"
)

df_est_d2_lag <- ajouter_WX(df_est_d2, W_d2, vars_lag_fisc, suffixe = "_W")
pdf_d2_lag    <- pdata.frame(df_est_d2_lag, index = c("iso2", "year"))

form_sdm_lag <- gdp_growth ~ lag_gdp_growth + gdp_rel_eu +
  lag_tauCAP + lag_tauWORK + lag_tauCONS +
  lag_d_tauCAP + lag_d_tauWORK + lag_d_tauCONS +
  openness + netlend2gdp + covid_shock +
  gdp_rel_eu_W +
  lag_tauCAP_W + lag_tauWORK_W + lag_tauCONS_W +
  lag_d_tauCAP_W + lag_d_tauWORK_W + lag_d_tauCONS_W +
  openness_W + netlend2gdp_W

sdm_lag_d2 <- spml(
  form_sdm_lag, data = pdf_d2_lag, listw = lw_d2,
  model = "random", effect = "individual", lag = TRUE, spatial.error = "none"
)

cat("=== TEST ENDOGENEITE (TAUX FISCAUX RETARDES t-1, W_inv_d2) ===\n")
print(extraire_diag_v2(sdm_lag_d2, "Random SDM (Fiscalité t-1)"))
print(summary(sdm_lag_d2))


# B. Sensibilité avec bondrate sur UE-26 (sans Estonie EE) ----------------------
keep_26  <- rownames(W_d2) != "EE"
W_d2_26  <- W_d2[keep_26, keep_26]
W_d2_26  <- W_d2_26 / rowSums(W_d2_26) # re-normalisation en ligne
lw_d2_26 <- mat2listw(W_d2_26, style = "W")

vars_26 <- c(
  "gdp_rel_eu",
  "tauCAP", "tauWORK", "tauCONS",
  "d_tauCAP", "d_tauWORK", "d_tauCONS",
  "openness", "netlend2gdp", "bondrate"
)

df_26 <- df_est %>%
  filter(iso2 != "EE") %>%
  arrange(iso2, year) %>%
  ajouter_WX(W_d2_26, vars_26, suffixe = "_W")

pdf_26 <- pdata.frame(df_26, index = c("iso2", "year"))

form_sdm_26 <- update(form_sdm_epure, . ~ . + bondrate + bondrate_W)

sdm_26 <- spml(
  form_sdm_26, data = pdf_26, listw = lw_d2_26,
  model = "random", effect = "individual", lag = TRUE, spatial.error = "none"
)

cat("\n=== SENSIBILITE BONDRATE (UE-26 SANS ESTONIE, W_inv_d2) ===\n")
print(extraire_diag_v2(sdm_26, "Random SDM UE-26 (+ bondrate)"))



# ==============================================================================
# BLOC 6 : PRODUCTION DES 3 FIGURES POUR LE RAPPORT (300 DPI)
# ==============================================================================

library(sf)
library(giscoR)
library(patchwork) # Si absent : install.packages("patchwork")

dir.create("figures", showWarnings = FALSE)

# Thème graphique sobre et lisible pour impression (rapport 4 pages)
theme_rapport <- theme_minimal(base_size = 11) +
  theme(
    plot.title       = element_text(face = "bold", size = 11.5),
    plot.subtitle    = element_text(size = 9.5, color = "grey35"),
    legend.position  = "bottom",
    legend.key.width = unit(1.2, "cm"),
    panel.grid.minor = element_blank()
  )


# ------------------------------------------------------------------------------
# FIGURE 1 : Cartographie exploratoire UE-27 (Moyennes 2014-2024)
# ------------------------------------------------------------------------------
ue27_sf <- gisco_get_countries(year = "2020", resolution = "20", epsg = "4326") %>%
  select(CNTR_ID, geometry) %>%
  filter(CNTR_ID %in% unique(df_est$iso2))

df_carte <- df_est %>%
  group_by(iso2) %>%
  summarise(
    gdp_growth_moy = mean(gdp_growth, na.rm = TRUE),
    tauCAP_moy     = mean(tauCAP, na.rm = TRUE),
    .groups        = "drop"
  )

ue27_data_sf <- ue27_sf %>%
  left_join(df_carte, by = c("CNTR_ID" = "iso2"))

p_carte_pib <- ggplot(ue27_data_sf) +
  geom_sf(aes(fill = gdp_growth_moy), color = "white", linewidth = 0.25) +
  coord_sf(xlim = c(-11, 35), ylim = c(34, 71), expand = FALSE) +
  scale_fill_viridis_c(option = "viridis", name = "Croissance PIB (%)") +
  labs(
    title    = "A. Croissance moyenne du PIB réel",
    subtitle = "UE-27, moyenne annuelle 2014–2024"
  ) +
  theme_rapport +
  theme(
    axis.text  = element_blank(),
    axis.ticks = element_blank(),
    panel.grid = element_blank()
  )

p_carte_cap <- ggplot(ue27_data_sf) +
  geom_sf(aes(fill = tauCAP_moy), color = "white", linewidth = 0.25) +
  coord_sf(xlim = c(-11, 35), ylim = c(34, 71), expand = FALSE) +
  scale_fill_viridis_c(option = "magma", direction = -1, name = "tauCAP (%)") +
  labs(
    title    = "B. Taux implicite moyen sur le capital",
    subtitle = "UE-27, moyenne annuelle 2014–2024"
  ) +
  theme_rapport +
  theme(
    axis.text  = element_blank(),
    axis.ticks = element_blank(),
    panel.grid = element_blank()
  )

fig1 <- p_carte_pib + p_carte_cap +
  plot_annotation(
    title = "Distribution spatiale de la croissance et de la fiscalité du capital (UE-27)",
    theme = theme(plot.title = element_text(face = "bold", size = 13, hjust = 0.5))
  )

ggsave("figures/fig1_cartes_ue27.png", fig1, width = 10, height = 5.2, dpi = 300, bg = "white")


# ------------------------------------------------------------------------------
# FIGURE 2 : Filtrage de l'autocorrélation spatiale (MCO vs Random SDM épuré)
# ------------------------------------------------------------------------------
moran_res_sdm_rand <- moran_par_annee(df_est_d2, "res_sdm_rand", lw_d2, "W_inv_d2")

df_moran_comp <- bind_rows(
  moran_res_mco      %>% mutate(Modele = "MCO Pooled (aspatial)"),
  moran_res_sdm_rand %>% mutate(Modele = "Random SDM épuré (W_inv_d2)")
) %>%
  mutate(Significatif = ifelse(p_value < 0.05, "p < 0.05", "Non signif."))

fig2 <- ggplot(df_moran_comp, aes(x = factor(year), y = moran_I, group = Modele, color = Modele)) +
  geom_hline(yintercept = 0, linetype = "dashed", color = "grey50") +
  geom_line(linewidth = 0.9) +
  geom_point(aes(shape = Significatif), size = 3) +
  scale_color_manual(values = c(
    "MCO Pooled (aspatial)"        = "#C0392B",
    "Random SDM épuré (W_inv_d2)" = "#1F618D"
  )) +
  scale_shape_manual(values = c("p < 0.05" = 16, "Non signif." = 1)) +
  labs(
    title    = "Test I de Moran sur les résidus : MCO aspatial vs Random SDM épuré",
    subtitle = "Le modèle SDM absorbe totalement les pics spatiaux (2018, 2020, 2023)",
    x        = "Année",
    y        = "Statistique I de Moran (W_inv_d2)",
    color    = "Modèle",
    shape    = "Seuil (5 %)"
  ) +
  theme_rapport

ggsave("figures/fig2_moran_filtrage.png", fig2, width = 8.5, height = 4.6, dpi = 300, bg = "white")


# ------------------------------------------------------------------------------
# FIGURE 3 : Double dépassement (Matrices W & VIIRS + Effets Directs/Indirects)
# ------------------------------------------------------------------------------

# Volet A : Comparaison de rho_Wy (+/- 1.96 * SE) selon la matrice et l'indicateur
extraire_rho_ic <- function(mod, label) {
  s      <- summary(mod)
  tables <- list(s$ARCoefTable, s$ErrCompTable, s$CoefTable)
  toutes <- do.call(rbind, tables[!sapply(tables, is.null)])
  est    <- as.numeric(toutes["lambda", 1])
  se     <- as.numeric(toutes["lambda", 2])
  
  tibble(
    Modele = label,
    rho    = est,
    ic_inf = est - 1.96 * se,
    ic_sup = est + 1.96 * se
  )
}

df_rho <- bind_rows(
  extraire_rho_ic(sdm_epure_trade,  "PIB ~ W_trade (Commerce)"),
  extraire_rho_ic(sdm_epure_random, "PIB ~ W_inv_d2 (Géo 1/d²)"),
  extraire_rho_ic(sdm_epure_d,      "PIB ~ W_inv_d (Géo 1/d)"),
  extraire_rho_ic(sdm_viirs_d2,     "VIIRS ~ W_inv_d2 (Satellite)"),
  extraire_rho_ic(sdm_viirs_trade,  "VIIRS ~ W_trade (Satellite)")
) %>%
  mutate(Modele = factor(Modele, levels = rev(Modele)))

p_rho <- ggplot(df_rho, aes(x = rho, y = Modele)) +
  geom_vline(xintercept = 0, linetype = "dashed", color = "grey50") +
  geom_errorbarh(aes(xmin = ic_inf, xmax = ic_sup), height = 0.2, color = "#2C3E50", linewidth = 0.8) +
  geom_point(size = 3.2, color = "#1F618D") +
  labs(
    title    = "A. Rétroaction spatiale (ρ_Wy) et IC à 95 %",
    subtitle = "W_trade domine pour le PIB ; l'effet résiste sous VIIRS",
    x        = "Paramètre autorégressif spatial (ρ)",
    y        = NULL
  ) +
  theme_rapport

# Volet B : Effets Directs vs Indirects sur les variables fiscales clés
imp_d2 <- calculer_impacts_sdm(sdm_epure_random, W_d2, c("tauCAP", "tauWORK", "tauCONS", "d_tauCONS")) %>%
  mutate(Matrice = "W_inv_d2")

imp_trade <- calculer_impacts_sdm(sdm_epure_trade, W_trade, c("tauCAP", "tauWORK", "tauCONS", "d_tauCONS")) %>%
  mutate(Matrice = "W_trade")

df_imp_long <- bind_rows(imp_d2, imp_trade) %>%
  select(variable, Matrice, Effet_Direct, Effet_Indirect) %>%
  pivot_longer(
    cols      = c(Effet_Direct, Effet_Indirect),
    names_to  = "Type",
    values_to = "Valeur"
  ) %>%
  mutate(Type = recode(
    Type,
    "Effet_Direct"   = "Effet Direct",
    "Effet_Indirect" = "Effet Indirect (Spillover)"
  ))

p_imp <- ggplot(df_imp_long, aes(x = variable, y = Valeur, fill = Type)) +
  geom_col(position = "dodge", width = 0.7) +
  geom_hline(yintercept = 0, color = "grey30", linewidth = 0.4) +
  facet_wrap(~ Matrice) +
  scale_fill_manual(values = c(
    "Effet Direct"               = "#2E86C1",
    "Effet Indirect (Spillover)" = "#E67E22"
  )) +
  labs(
    title    = "B. Décomposition des impacts fiscaux",
    subtitle = "Domination nette des débordements spatiaux",
    x        = NULL,
    y        = "Impact marginal sur la croissance (pts)",
    fill     = NULL
  ) +
  theme_rapport +
  theme(axis.text.x = element_text(angle = 20, hjust = 1))

fig3 <- p_rho + p_imp + plot_layout(widths = c(1, 1.35))

ggsave("figures/fig3_double_depassement.png", fig3, width = 11.5, height = 4.8, dpi = 300, bg = "white")

cat("Les 3 figures ont été enregistrées dans le dossier 'figures/'.\n")







# ==============================================================================
# BLOC 7 : TESTS DE SIGNIFICATIVITE DES EFFETS DIRECTS, INDIRECTS ET TOTAUX
# Méthodes : (1) Monte Carlo / Krinsky-Robb (LeSage & Pace, 2009)
#            (2) Méthode Delta analytique exacte
#            avec matrice Var-Cov CONJOINTE exacte (rho, beta, theta)
# ==============================================================================

library(numDeriv) # Ne pas charger library(MASS) -> utiliser MASS::mvrnorm

# 7.0 Diagnostic rapide de ce que stocke splm dans l'objet Random SDM ----------
cat("=== 7.0 DIAGNOSTIC STRUCTURE VCOV DE sdm_epure_random ===\n")
cat("Eléments de l'objet :", paste(names(sdm_epure_random), collapse = ", "), "\n")
cat("'lambda' (rho_Wy) présent dans mod$vcov ? :",
    "lambda" %in% rownames(sdm_epure_random$vcov), "\n\n")


# 7.1 Matrice Var-Cov conjointe exacte (rho, beta, theta) via Hessien MLE ------
extraire_vcov_conjoint <- function(mod, df, form, W, is_random = TRUE, verbose = TRUE) {
  # Harmonisation stricte de l'ordre : (année, iso2) aligné sur W
  df_sorted <- as.data.frame(df) %>%
    mutate(
      iso2_chr = as.character(iso2),
      year_num = as.numeric(as.character(year))
    ) %>%
    arrange(year_num, iso2_chr)
  
  N      <- nrow(W)
  annees <- sort(unique(df_sorted$year_num))
  T_len  <- length(annees)
  stopifnot(nrow(df_sorted) == N * T_len)
  stopifnot(all(abs(rowSums(W) - 1) < 1e-10))
  
  for (yr in annees) {
    sub_iso <- df_sorted$iso2_chr[df_sorted$year_num == yr]
    stopifnot(identical(sub_iso, rownames(W)))
  }
  
  # Extraction y, Wy et X alignés exactement sur mod$coefficients
  y_var  <- all.vars(form)[1]
  Y_mat  <- matrix(as.numeric(df_sorted[[y_var]]), nrow = N, ncol = T_len)
  Wy_mat <- W %*% Y_mat
  
  beta_splm <- mod$coefficients
  X_full    <- model.matrix(form, data = df_sorted)
  stopifnot(all(names(beta_splm) %in% colnames(X_full)))
  X_mat <- X_full[, names(beta_splm), drop = FALSE]
  
  # Mise à l'échelle interne de X (sans centrer) pour stabiliser BFGS & Hessien
  x_scales <- apply(X_mat, 2, function(col) {
    s <- sd(col)
    if (!is.finite(s) || s < 1e-12) 1 else s
  })
  X_tilde <- sweep(X_mat, 2, x_scales, "/")
  
  # Bornes de stationnarité spatiale de rho à partir des valeurs propres de W
  ev      <- eigen(W, only.values = TRUE)$values
  ev_real <- Re(ev[abs(Im(ev)) < 1e-10])
  rho_min <- 1 / min(ev_real[ev_real < 0])
  rho_max <- 1 / max(ev_real[ev_real > 0])
  
  # Valeurs initiales depuis l'estimation splm
  s_mod <- summary(mod)
  rho_splm <- if (!is.null(mod$arcoef) && "lambda" %in% names(mod$arcoef)) {
    unname(mod$arcoef["lambda"])
  } else {
    unname(s_mod$ARCoefTable["lambda", 1])
  }
  phi_splm <- if (!is_random) {
    0
  } else if (!is.null(mod$errcomp) && "phi" %in% names(mod$errcomp)) {
    unname(mod$errcomp["phi"])
  } else if (!is.null(s_mod$ErrCompTable) && "phi" %in% rownames(s_mod$ErrCompTable)) {
    unname(s_mod$ErrCompTable["phi", 1])
  } else {
    0.1
  }
  ll_splm <- mod$logLik
  if (is.null(ll_splm) || length(ll_splm) == 0) ll_splm <- mod$ll
  if (is.null(ll_splm) || length(ll_splm) == 0) ll_splm <- NA_real_
  
  rho_init        <- min(max(rho_splm, rho_min + 1e-4), rho_max - 1e-4)
  beta_tilde_init <- beta_splm * x_scales
  
  # Log-vraisemblance négative exacte du panel spatial RE/Pooled SDM
  build_neg_ll <- function(use_re) {
    function(par_t) {
      log_s2 <- par_t[1]
      s2     <- exp(log_s2)
      if (use_re) {
        log_phi <- par_t[2]
        phi     <- exp(log_phi)
        rho     <- par_t[3]
        beta_t  <- par_t[-(1:3)]
      } else {
        phi    <- 0
        rho    <- par_t[2]
        beta_t <- par_t[-(1:2)]
      }
      
      if (!is.finite(s2) || s2 <= 0 || !is.finite(phi) || phi < 0) return(1e12)
      if (!is.finite(rho) || rho <= rho_min + 1e-6 || rho >= rho_max - 1e-6) return(1e12)
      
      r_vec  <- as.numeric(Y_mat - rho * Wy_mat) - as.numeric(X_tilde %*% beta_t)
      R_mat  <- matrix(r_vec, nrow = N, ncol = T_len)
      r_bar  <- rowMeans(R_mat)
      W_sse  <- sum((R_mat - r_bar)^2)
      B_sse  <- T_len * sum(r_bar^2)
      quad   <- W_sse + B_sse / (1 + T_len * phi)
      logdet <- sum(log(Mod(1 - rho * ev)))
      
      ll <- -0.5 * N * T_len * log(2 * pi) -
        0.5 * N * T_len * log_s2 -
        0.5 * N * log(1 + T_len * phi) +
        T_len * logdet -
        0.5 * quad / s2
      
      if (!is.finite(ll)) return(1e12)
      -ll
    }
  }
  
  # Calcul de sigma2 initial cohérent
  r0_vec  <- as.numeric(Y_mat - rho_init * Wy_mat) - as.numeric(X_mat %*% beta_splm)
  R0_mat  <- matrix(r0_vec, nrow = N, ncol = T_len)
  r0_bar  <- rowMeans(R0_mat)
  s2_init <- (sum((R0_mat - r0_bar)^2) + T_len * sum(r0_bar^2) / (1 + T_len * max(phi_splm, 0))) / (N * T_len)
  
  use_re <- is_random
  if (use_re && phi_splm < 1e-5) {
    if (verbose) message("Note : phi ~ 0 (au bord), bascule automatique vers Hessien Pooled.")
    use_re <- FALSE
  }
  
  # Polissage BFGS exact à partir de la solution splm
  fit_mle <- function(re_flag) {
    neg_ll <- build_neg_ll(re_flag)
    if (re_flag) {
      par_init  <- c(log_s2 = log(s2_init), log_phi = log(max(phi_splm, 1e-4)), rho = rho_init, beta_tilde_init)
      scale_vec <- c(1, 1, 1, x_scales)
    } else {
      par_init  <- c(log_s2 = log(s2_init), rho = rho_init, beta_tilde_init)
      scale_vec <- c(1, 1, x_scales)
    }
    opt <- optim(
      par     = par_init,
      fn      = neg_ll,
      method  = "BFGS",
      control = list(reltol = 1e-13, maxit = 2000)
    )
    list(opt = opt, neg_ll = neg_ll, scale_vec = scale_vec, use_re = re_flag)
  }
  
  res <- fit_mle(use_re)
  
  # Repli propre si log_phi converge vers 0 (variance aléatoire nulle)
  if (res$use_re && exp(res$opt$par["log_phi"]) < 1e-5) {
    if (verbose) message("Note : phi_MLE < 1e-5 (bord), recalcul du Hessien en Pooled.")
    res <- fit_mle(FALSE)
  }
  
  # Hessien numérique exact + vérification définie positive
  H_t <- numDeriv::hessian(func = res$neg_ll, x = res$opt$par)
  H_t <- 0.5 * (H_t + t(H_t))
  eig_H <- eigen(H_t, symmetric = TRUE, only.values = TRUE)$values
  
  if (min(eig_H) <= 0) {
    if (res$use_re) {
      warning("Hessien RE non défini positif (phi proche de 0) : bascule vers Pooled.")
      res   <- fit_mle(FALSE)
      H_t   <- numDeriv::hessian(func = res$neg_ll, x = res$opt$par)
      H_t   <- 0.5 * (H_t + t(H_t))
      eig_H <- eigen(H_t, symmetric = TRUE, only.values = TRUE)$values
    }
    if (min(eig_H) <= 0) {
      stop("Impossible d'inverser le Hessien : valeur propre minimale = ", signif(min(eig_H), 4))
    }
  }
  
  # Retour à l'échelle originale des coefficients (rho, beta, theta)
  V_tilde  <- solve(H_t)
  V_orig   <- V_tilde / outer(res$scale_vec, res$scale_vec)
  par_orig <- res$opt$par / res$scale_vec
  rownames(V_orig) <- colnames(V_orig) <- names(par_orig)
  
  idx_rb  <- c("rho", names(beta_splm))
  est_rb  <- par_orig[idx_rb]
  vcov_rb <- V_orig[idx_rb, idx_rb, drop = FALSE]
  ll_mle  <- -res$opt$value
  g_norm  <- max(abs(numDeriv::grad(res$neg_ll, res$opt$par)))
  
  # Vérification croisée MLE exact vs splm
  if (verbose) {
    se_beta_splm <- s_mod$CoefTable[names(beta_splm), 2]
    se_beta_mle  <- sqrt(diag(vcov_rb))[names(beta_splm)]
    se_rho_mle   <- sqrt(vcov_rb["rho", "rho"])
    se_rho_splm  <- if (!is.null(s_mod$ARCoefTable) && "lambda" %in% rownames(s_mod$ARCoefTable)) {
      unname(s_mod$ARCoefTable["lambda", 2])
    } else {
      NA_real_
    }
    cat(sprintf(
      "  [Vérif MLE vs splm] ΔLogLik = %.4f | max|Δbeta| = %.2e | |Δrho| = %.2e | max|ΔSE_beta| = %.2e | SE_rho = %.4f (splm: %.4f) | ||grad||∞ = %.2e\n",
      ll_mle - as.numeric(ll_splm)[1],
      max(abs(est_rb[names(beta_splm)] - beta_splm)),
      abs(est_rb["rho"] - rho_splm),
      max(abs(se_beta_mle - se_beta_splm)),
      se_rho_mle, se_rho_splm, g_norm
    ))
  }
  
  list(
    est       = est_rb,
    vcov      = vcov_rb,
    par_all   = par_orig,
    use_re    = res$use_re,
    ll_mle    = ll_mle,
    s2_eps    = exp(unname(par_orig["log_s2"])),
    phi       = if (res$use_re) exp(unname(par_orig["log_phi"])) else 0,
    ev        = ev,
    rho_min   = rho_min,
    rho_max   = rho_max,
    N         = N,
    T_len     = T_len,
    y_var     = y_var,
    beta_names = names(beta_splm)
  )
}


# 7.2 Fonction principale : Monte Carlo (Krinsky-Robb) + Méthode Delta ---------
tester_impacts_sdm <- function(vcov_obj, W, vars_base, nom_modele = "",
                               R = 10000L, seed = 2026L, alpha = 0.05) {
  stopifnot(all(abs(rowSums(W) - 1) < 1e-10))
  
  est     <- vcov_obj$est
  V_joint <- vcov_obj$vcov
  ev      <- vcov_obj$ev
  rho_hat <- unname(est["rho"])
  b_names <- vcov_obj$beta_names
  beta_h  <- est[b_names]
  
  # Traces exactes via valeurs propres (et dérivées analytiques pour Delta)
  c1_fn  <- function(r) mean(Re(1 / (1 - r * ev)))
  c2_fn  <- function(r) mean(Re(ev / (1 - r * ev)))
  c1p_fn <- function(r) mean(Re(ev / (1 - r * ev)^2))
  c2p_fn <- function(r) mean(Re(ev^2 / (1 - r * ev)^2))
  
  # Contrôle exact contre l'inversion matricielle (I_N - rho*W)^(-1)
  M_hat <- solve(diag(nrow(W)) - rho_hat * W)
  stopifnot(abs(mean(diag(M_hat)) - c1_fn(rho_hat)) < 1e-10)
  stopifnot(abs(mean(diag(M_hat %*% W)) - c2_fn(rho_hat)) < 1e-10)
  
  c1_0   <- c1_fn(rho_hat)
  c2_0   <- c2_fn(rho_hat)
  c1p_0  <- c1p_fn(rho_hat)
  c2p_0  <- c2p_fn(rho_hat)
  mult_0 <- 1 / (1 - rho_hat)
  
  # Tirages Monte Carlo joints (filtrés dans le domaine stationnaire de rho)
  set.seed(seed)
  V_sym <- 0.5 * (V_joint + t(V_joint))
  draws_list <- list()
  n_ok <- 0L
  iter <- 0L
  batch <- max(R, 2000L)
  
  while (n_ok < R && iter < 60L) {
    iter <- iter + 1L
    cand <- MASS::mvrnorm(n = batch, mu = est, Sigma = V_sym)
    keep <- (cand[, "rho"] > vcov_obj$rho_min + 1e-5) &
      (cand[, "rho"] < vcov_obj$rho_max - 1e-5)
    if (any(keep)) {
      draws_list[[iter]] <- cand[keep, , drop = FALSE]
      n_ok <- n_ok + sum(keep)
    }
  }
  stopifnot(n_ok >= R)
  draws_all <- do.call(rbind, draws_list)[seq_len(R), , drop = FALSE]
  
  # Facteurs spatiaux calculés une seule fois pour les R tirages
  rho_vec  <- draws_all[, "rho"]
  c1_vec   <- vapply(rho_vec, c1_fn, numeric(1))
  c2_vec   <- vapply(rho_vec, c2_fn, numeric(1))
  mult_vec <- 1 / (1 - rho_vec)
  
  etoiles <- function(p) {
    case_when(
      p < 0.01 ~ "***",
      p < 0.05 ~ "**",
      p < 0.10 ~ "*",
      TRUE     ~ ""
    )
  }
  
  resumer_effet <- function(v, type_eff, pt, dr, se_del) {
    moy_mc <- mean(dr)
    se_mc  <- sd(dr)
    z_mc   <- moy_mc / se_mc
    p_mc_n <- 2 * pnorm(-abs(z_mc))
    p_mc_e <- min(1, 2 * min(mean(dr <= 0), mean(dr >= 0)))
    q_ci   <- unname(quantile(dr, probs = c(alpha / 2, 1 - alpha / 2)))
    z_del  <- pt / se_del
    p_del  <- 2 * pnorm(-abs(z_del))
    
    tibble(
      Modele    = nom_modele,
      variable  = v,
      Effet     = type_eff,
      Est_Point = round(pt, 4),
      Moy_MC    = round(moy_mc, 4),
      SE_MC     = round(se_mc, 4),
      z_MC      = round(z_mc, 3),
      p_MC_norm = round(p_mc_n, 4),
      p_MC_emp  = round(p_mc_e, 4),
      IC95_inf  = round(q_ci[1], 4),
      IC95_sup  = round(q_ci[2], 4),
      Signif    = etoiles(p_mc_n),
      SE_Delta  = round(se_del, 4),
      p_Delta   = round(p_del, 4),
      Signif_D  = etoiles(p_del)
    )
  }
  
  map_dfr(vars_base, function(v) {
    v_w   <- paste0(v, "_W")
    has_b <- v %in% b_names
    has_t <- v_w %in% b_names
    
    b_hat <- if (has_b) unname(beta_h[v]) else 0
    t_hat <- if (has_t) unname(beta_h[v_w]) else 0
    
    b_dr <- if (has_b) draws_all[, v] else rep(0, R)
    t_dr <- if (has_t) draws_all[, v_w] else rep(0, R)
    
    # Estimations ponctuelles exactes (LeSage & Pace)
    dir_pt <- b_hat * c1_0 + t_hat * c2_0
    tot_pt <- (b_hat + t_hat) * mult_0
    ind_pt <- tot_pt - dir_pt
    
    # Distributions simulées (garantit Direct + Indirect = Total à chaque tirage)
    dir_dr <- b_dr * c1_vec + t_dr * c2_vec
    tot_dr <- (b_dr + t_dr) * mult_vec
    ind_dr <- tot_dr - dir_dr
    
    # Méthode Delta analytique exacte : dM/drho = M * W * M
    sub_names <- c("rho", if (has_b) v, if (has_t) v_w)
    V_sub     <- V_sym[sub_names, sub_names, drop = FALSE]
    g_dir     <- c(b_hat * c1p_0 + t_hat * c2p_0, if (has_b) c1_0,   if (has_t) c2_0)
    g_tot     <- c((b_hat + t_hat) * mult_0^2,    if (has_b) mult_0, if (has_t) mult_0)
    g_ind     <- g_tot - g_dir
    
    se_dir_d <- sqrt(as.numeric(t(g_dir) %*% V_sub %*% g_dir))
    se_ind_d <- sqrt(as.numeric(t(g_ind) %*% V_sub %*% g_ind))
    se_tot_d <- sqrt(as.numeric(t(g_tot) %*% V_sub %*% g_tot))
    
    bind_rows(
      resumer_effet(v, "Direct",   dir_pt, dir_dr, se_dir_d),
      resumer_effet(v, "Indirect", ind_pt, ind_dr, se_ind_d),
      resumer_effet(v, "Total",    tot_pt, tot_dr, se_tot_d)
    )
  })
}


# 7.3 Exécution sur tous les modèles du projet ---------------------------------
vars_impacts_lag <- c(
  "gdp_rel_eu",
  "lag_tauCAP", "lag_tauWORK", "lag_tauCONS",
  "lag_d_tauCAP", "lag_d_tauWORK", "lag_d_tauCONS",
  "openness", "netlend2gdp"
)

vars_impacts_26 <- c(vars_impacts, "bondrate")

cat("=== 7.3 EXTRACTION DES MATRICES VAR-COV CONJOINTES EXACTES ===\n")
cat("1) Random SDM épuré (W_inv_d2) :\n")
vc_d2      <- extraire_vcov_conjoint(sdm_epure_random, df_est_d2,    form_sdm_epure, W_d2,    is_random = TRUE)
cat("2) Pooled SDM épuré (W_inv_d2) :\n")
vc_pool_d2 <- extraire_vcov_conjoint(sdm_epure_pooled, df_est_d2,    form_sdm_epure, W_d2,    is_random = FALSE)
cat("3) Random SDM épuré (W_inv_d) :\n")
vc_d       <- extraire_vcov_conjoint(sdm_epure_d,      df_est_d,     form_sdm_epure, W_d,     is_random = TRUE)
cat("4) Random SDM épuré (W_trade) :\n")
vc_trade   <- extraire_vcov_conjoint(sdm_epure_trade,  df_est_trade, form_sdm_epure, W_trade, is_random = TRUE)
cat("5) VIIRS Random SDM (W_inv_d2) :\n")
vc_viirs2  <- extraire_vcov_conjoint(sdm_viirs_d2,     df_est_d2,    form_viirs,     W_d2,    is_random = TRUE)
cat("6) VIIRS Random SDM (W_trade) :\n")
vc_viirst  <- extraire_vcov_conjoint(sdm_viirs_trade,  df_est_trade, form_viirs,     W_trade, is_random = TRUE)
cat("7) Fiscalité retardée t-1 (W_inv_d2) :\n")
vc_lag     <- extraire_vcov_conjoint(sdm_lag_d2,       df_est_d2_lag, form_sdm_lag,  W_d2,    is_random = TRUE)
cat("8) UE-26 + bondrate (W_inv_d2) :\n")
vc_26      <- extraire_vcov_conjoint(sdm_26,           df_26,        form_sdm_26,    W_d2_26, is_random = TRUE)

# Calcul des impacts + tests (R = 10 000 tirages stationnaires)
res_impacts_d2     <- tester_impacts_sdm(vc_d2,      W_d2,    vars_impacts,     "PIB_Random_W_inv_d2", R = 10000L)
res_impacts_pool   <- tester_impacts_sdm(vc_pool_d2, W_d2,    vars_impacts,     "PIB_Pooled_W_inv_d2", R = 10000L)
res_impacts_d      <- tester_impacts_sdm(vc_d,       W_d,     vars_impacts,     "PIB_Random_W_inv_d",  R = 10000L)
res_impacts_trade  <- tester_impacts_sdm(vc_trade,   W_trade, vars_impacts,     "PIB_Random_W_trade",  R = 10000L)
res_impacts_viirs2 <- tester_impacts_sdm(vc_viirs2,  W_d2,    vars_impacts,     "VIIRS_W_inv_d2",      R = 10000L)
res_impacts_viirst <- tester_impacts_sdm(vc_viirst,  W_trade, vars_impacts,     "VIIRS_W_trade",       R = 10000L)
res_impacts_lag    <- tester_impacts_sdm(vc_lag,     W_d2,    vars_impacts_lag, "PIB_LagFisc_W_d2",    R = 10000L)
res_impacts_26     <- tester_impacts_sdm(vc_26,      W_d2_26, vars_impacts_26,  "PIB_UE26_bondrate",   R = 10000L)

# Affichage détaillé des 2 modèles centraux du rapport
cat("\n=== IMPACTS & SIGNIFICATIVITE : RANDOM SDM EPURE (W_inv_d2) ===\n")
print(res_impacts_d2 %>% select(-Modele), n = 30)

cat("\n=== IMPACTS & SIGNIFICATIVITE : RANDOM SDM EPURE (W_trade) ===\n")
print(res_impacts_trade %>% select(-Modele), n = 30)

# Compilation globale + export CSV
tous_impacts <- bind_rows(
  res_impacts_d2, res_impacts_pool, res_impacts_d, res_impacts_trade,
  res_impacts_viirs2, res_impacts_viirst, res_impacts_lag, res_impacts_26
)
dir.create("outputs", showWarnings = FALSE)
write_csv(tous_impacts, "outputs/resultats_impacts_significativite.csv")
cat("\nExport complet enregistré : outputs/resultats_impacts_significativite.csv\n")


# 7.4 Export corrigé des lignes LaTeX pour le Tableau 4 (virgule FR) ----------
fmt_fr <- function(x, digits = 3, stars = "") {
  s <- formatC(x, format = "f", digits = digits, decimal.mark = ",")
  s <- sub(",", "{,}", s, fixed = TRUE)
  if (nzchar(stars)) paste0("$", s, "^{", stars, "}$") else paste0("$", s, "$")
}

vars_tab <- c("tauCAP", "tauWORK", "tauCONS", "d_tauCONS", "openness", "netlend2gdp")

tab_ltx <- left_join(
  res_impacts_d2 %>%
    filter(variable %in% vars_tab) %>%
    select(variable, Effet, Est_d2 = Est_Point, SE_d2 = SE_MC, S_d2 = Signif),
  res_impacts_trade %>%
    filter(variable %in% vars_tab) %>%
    select(variable, Effet, Est_tr = Est_Point, SE_tr = SE_MC, S_tr = Signif),
  by = c("variable", "Effet")
) %>%
  pivot_wider(
    names_from  = Effet,
    values_from = c(Est_d2, SE_d2, S_d2, Est_tr, SE_tr, S_tr)
  ) %>%
  mutate(variable = factor(variable, levels = vars_tab)) %>%
  arrange(variable)

cat("\n=== LIGNES LATEX POUR LE TABLEAU 4 (estimation + étoiles, SE en dessous) ===\n")
for (i in seq_len(nrow(tab_ltx))) {
  r <- tab_ltx[i, ]
  v_tex <- gsub("_", "\\_", as.character(r$variable), fixed = TRUE)
  cat(sprintf(
    "\\texttt{%s} & %s & %s & %s & %s & %s & %s \\\\\n",
    v_tex,
    fmt_fr(r$Est_d2_Direct, 3, r$S_d2_Direct),
    fmt_fr(r$Est_d2_Indirect, 3, r$S_d2_Indirect),
    fmt_fr(r$Est_d2_Total, 3, r$S_d2_Total),
    fmt_fr(r$Est_tr_Direct, 3, r$S_tr_Direct),
    fmt_fr(r$Est_tr_Indirect, 3, r$S_tr_Indirect),
    fmt_fr(r$Est_tr_Total, 3, r$S_tr_Total)
  ))
  cat(sprintf(
    " & {\\tiny(%s)} & {\\tiny(%s)} & {\\tiny(%s)} & {\\tiny(%s)} & {\\tiny(%s)} & {\\tiny(%s)} \\\\\n",
    sub(",", "{,}", formatC(r$SE_d2_Direct,   format = "f", digits = 3, decimal.mark = ","), fixed = TRUE),
    sub(",", "{,}", formatC(r$SE_d2_Indirect, format = "f", digits = 3, decimal.mark = ","), fixed = TRUE),
    sub(",", "{,}", formatC(r$SE_d2_Total,    format = "f", digits = 3, decimal.mark = ","), fixed = TRUE),
    sub(",", "{,}", formatC(r$SE_tr_Direct,   format = "f", digits = 3, decimal.mark = ","), fixed = TRUE),
    sub(",", "{,}", formatC(r$SE_tr_Indirect, format = "f", digits = 3, decimal.mark = ","), fixed = TRUE),
    sub(",", "{,}", formatC(r$SE_tr_Total,    format = "f", digits = 3, decimal.mark = ","), fixed = TRUE)
  ))
}


# 7.5 Figure 4 corrigée (compatible ggplot2 4.0.0) -----------------------------
df_plot_ic <- bind_rows(res_impacts_d2, res_impacts_trade) %>%
  filter(variable %in% c("tauCAP", "tauWORK", "tauCONS", "d_tauCONS")) %>%
  mutate(
    Matrice = recode(
      Modele,
      "PIB_Random_W_inv_d2" = "W_inv_d2 (Géographique)",
      "PIB_Random_W_trade"  = "W_trade (Commerciale)"
    ),
    Effet       = factor(Effet, levels = c("Direct", "Indirect", "Total")),
    Signif_5pct = ifelse(p_MC_norm < 0.05, "p < 0,05", "Non signif.")
  )

fig4 <- ggplot(df_plot_ic, aes(x = Est_Point, y = variable, color = Signif_5pct)) +
  geom_vline(xintercept = 0, linetype = "dashed", color = "grey45") +
  geom_errorbar(
    aes(xmin = IC95_inf, xmax = IC95_sup),
    orientation = "y",
    width       = 0.22,
    linewidth   = 0.8
  ) +
  geom_point(size = 2.8) +
  facet_grid(Matrice ~ Effet, scales = "free_x") +
  scale_color_manual(values = c("p < 0,05" = "#C0392B", "Non signif." = "#7F8C8D")) +
  labs(
    title    = "Impacts spatiaux fiscaux et intervalles de confiance à 95 % (LeSage & Pace)",
    subtitle = "Simulation Monte Carlo conjointe (R = 10 000 tirages stationnaires)",
    x        = "Impact marginal sur la croissance du PIB (pts)",
    y        = NULL,
    color    = "Seuil (5 %)"
  ) +
  theme_rapport

ggsave("figures/fig4_impacts_ic95.png", fig4, width = 10.5, height = 5.4, dpi = 300, bg = "white")
