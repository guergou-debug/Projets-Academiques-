# Chargement des bibliothèques nécssaires à l'analyse

library(dplyr)
library(readr)
library(ggplot2)
library(tidyverse)
library(mFilter)

# Importer la base World Bank
series <- read_csv("niger_wdi_macro.csv")
names(series)
dim(series)
head(series,10)

# Valeurs manquantes pour la colonne valeur 
sum(is.na(series$value))

# Verification de la couverture des series
series %>%
  filter(!is.na(value)) %>%
  group_by(indicator_id, indicator_name) %>%
  summarise(
    debut       = min(year),
    fin         = max(year),
    n_obs       = n(),
    n_manquants = sum(is.na(series$value[series$indicator_id == first(indicator_id)])),
    .groups     = "drop"
  ) %>%
  arrange(debut, indicator_id) %>%
  print(n = 20)


# Construction de la base de travail 
# 1. Filtrer 1990-2024 et exclure les 2 taux d'intérêt
df_1990 <- series %>%
  filter(
    year >= 1990,
    year <= 2024,
    !indicator_id %in% c("FR.INR.LEND", "FR.INR.RINR")
  ) %>%
  select(year, indicator_id, value) %>%
  pivot_wider(
    names_from  = indicator_id,
    values_from = value
  ) %>%
  arrange(year) %>%
  rename(
    pib_reel   = NY.GDP.MKTP.KN,
    solde_ext  = NE.RSB.GNFS.ZS,
    tx_change  = PA.NUS.FCRF,
    inf_defl   = NY.GDP.DEFL.KD.ZG,
    m2_pib     = FM.LBL.BMNY.GD.ZS,
    credit_pib = FS.AST.PRVT.GD.ZS,
    ipc        = FP.CPI.TOTL,
    inf_ipc    = FP.CPI.TOTL.ZG,
    conso_men  = NE.CON.PRVT.KD,
    conso_pub  = NE.CON.GOVT.KD,
    fbcf       = NE.GDI.FTOT.KD,
    exports    = NE.EXP.GNFS.KD,
    imports    = NE.IMP.GNFS.KD
  )

# 2. Passage en 100 * log(x) pour les grandeurs en niveau
vars_log <- c(
  "pib_reel", "tx_change", "ipc", "conso_men",
  "conso_pub", "fbcf", "exports", "imports"
)

df_trans <- df_1990 %>%
  mutate(across(all_of(vars_log), ~ 100 * log(.x)))

# 3. Vérifier l'absence de NA et les ordres de grandeur
colSums(is.na(df_trans))
summary(df_trans)


# Visualisation des séries brutes
# 1. Libellés clairs pour chaque série de df_trans
labels_vars <- c(
  pib_reel   = "PIB réel (100 × log)",
  conso_men  = "Consommation ménages (100 × log)",
  conso_pub  = "Consommation publique (100 × log)",
  fbcf       = "Investissement / FBCF (100 × log)",
  exports    = "Exportations (100 × log)",
  imports    = "Importations (100 × log)",
  ipc        = "IPC (100 × log)",
  tx_change  = "Taux de change (100 × log)",
  inf_ipc    = "Inflation IPC (% annuel)",
  inf_defl   = "Inflation déflateur PIB (% annuel)",
  solde_ext  = "Solde extérieur (% du PIB)",
  m2_pib     = "Masse monétaire M2 (% du PIB)",
  credit_pib = "Crédit au secteur privé (% du PIB)"
)

# 2. Passage en format long et affichage
df_trans %>%
  pivot_longer(
    cols      = -year,
    names_to  = "variable",
    values_to = "valeur"
  ) %>%
  mutate(
    variable_label = factor(labels_vars[variable], levels = labels_vars)
  ) %>%
  ggplot(aes(x = year, y = valeur)) +
  geom_line(color = "#0072B2", linewidth = 0.8) +
  geom_point(color = "#0072B2", size = 1.1) +
  facet_wrap(~ variable_label, scales = "free_y", ncol = 3) +
  labs(
    title    = "Séries macroéconomiques transformées du Niger (1990–2024)",
    subtitle = "Base df_trans : 100 × log pour les niveaux, valeurs brutes pour les ratios et taux (%)",
    x        = NULL,
    y        = NULL,
    caption  = "Source : Banque mondiale (WDI)"
  ) +
  theme_minimal(base_size = 10) +
  theme(
    strip.text       = element_text(face = "bold", size = 8.5),
    panel.grid.minor = element_blank()
  )




vars <- setdiff(names(df_trans), "year")

# 1. Extraction des cycles selon les 4 méthodes
df_cycles <- bind_rows(
  lapply(vars, function(v) {
    y <- df_trans[[v]]
    
    tibble(
      year         = df_trans$year,
      variable     = v,
      `BP(2,8)`    = as.numeric(bkfilter(y, pl = 2, pu = 8, nfix = 3, type = "fixed")$cycle),
      `HP (λ=10)`  = as.numeric(hpfilter(y, freq = 10, type = "lambda")$cycle),
      `HP (λ=100)` = as.numeric(hpfilter(y, freq = 100, type = "lambda")$cycle),
      `Diff. 1re`  = c(NA, diff(y))
    )
  })
)

# 2. Fonction de calcul des faits stylisés (par rapport au PIB réel)
calcul_faits_stylises <- function(df_cyc, methode_col) {
  df_m <- df_cyc %>%
    select(year, variable, val = all_of(methode_col)) %>%
    pivot_wider(
      names_from  = variable,
      values_from = val
    ) %>%
    arrange(year)
  
  pib    <- df_m$pib_reel
  sd_pib <- sd(pib, na.rm = TRUE)
  
  bind_rows(
    lapply(vars, function(v) {
      x    <- df_m[[v]]
      sd_x <- sd(x, na.rm = TRUE)
      
      # Corrélations croisées : corr(x_{t+k}, PIB_t)
      # k < 0 (lag)  => x précède le PIB (variable avancée / leading)
      # k = 0        => contemporaine (procyclique > 0, contracyclique < 0)
      # k > 0 (lead) => x suit le PIB (variable retardée / lagging)
      c_m2 <- cor(lag(x, 2),  pib, use = "complete.obs")
      c_m1 <- cor(lag(x, 1),  pib, use = "complete.obs")
      c_0  <- cor(x,          pib, use = "complete.obs")
      c_p1 <- cor(lead(x, 1), pib, use = "complete.obs")
      c_p2 <- cor(lead(x, 2), pib, use = "complete.obs")
      
      corrs   <- c(`t-2` = c_m2, `t-1` = c_m1, `t` = c_0, `t+1` = c_p1, `t+2` = c_p2)
      pic_nom <- names(which.max(abs(corrs)))
      pic_val <- corrs[pic_nom]
      
      tibble(
        variable    = v,
        sd_abs      = round(sd_x, 2),
        vol_rel     = round(sd_x / sd_pib, 2),
        `corr(t-2)` = round(c_m2, 2),
        `corr(t-1)` = round(c_m1, 2),
        `corr(t)`   = round(c_0, 2),
        `corr(t+1)` = round(c_p1, 2),
        `corr(t+2)` = round(c_p2, 2),
        orientation = case_when(
          c_0 >= 0.25  ~ "Procyclique",
          c_0 <= -0.25 ~ "Contracyclique",
          TRUE         ~ "Acyclique (à t=0)"
        ),
        timing      = case_when(
          abs(pic_val) < 0.25           ~ "Faible lien",
          pic_nom %in% c("t-2", "t-1")  ~ paste0("Avancée (", pic_nom, ")"),
          pic_nom == "t"                ~ "Synchrone (t)",
          TRUE                          ~ paste0("Retardée (", pic_nom, ")")
        )
      )
    })
  )
}

# 3. Résultats pour le filtre passe-bande BP(2,8)
faits_bp <- calcul_faits_stylises(df_cycles, "BP(2,8)")
print(faits_bp, n = 15, width = Inf)




# 1. Extraire le cycle du PIB réel (BP(2,8)) comme référence
pib_cycle <- df_cycles %>%
  filter(variable == "pib_reel") %>%
  select(year, pib_cycle = `BP(2,8)`)

# 2. Joindre aux autres variables
df_cyc_plot <- df_cycles %>%
  filter(variable != "pib_reel") %>%
  left_join(pib_cycle, by = "year")

# 3. Graphique des cycles BP(2,8) comparés au cycle du PIB réel
ggplot(df_cyc_plot, aes(x = year)) +
  geom_hline(yintercept = 0, color = "#999999", linewidth = 0.4) +
  geom_line(
    aes(y = pib_cycle, linetype = "PIB réel (réf.)"),
    color     = "#222222",
    linewidth = 0.6,
    na.rm     = TRUE
  ) +
  geom_line(
    aes(y = `BP(2,8)`, color = "Composante cyclique"),
    linewidth = 0.8,
    na.rm     = TRUE
  ) +
  facet_wrap(~ variable, scales = "free_y", ncol = 3) +
  scale_color_manual(values = c("Composante cyclique" = "#0072B2")) +
  scale_linetype_manual(values = c("PIB réel (réf.)" = "dashed")) +
  labs(
    title    = "Cycles économiques du Niger (1993–2021) — Filtre Passe-Bande BP(2,8)",
    subtitle = "Comparaison de chaque indicateur (bleu) avec le cycle du PIB réel (pointillés noirs)",
    x        = NULL,
    y        = "Écart cyclique",
    color    = NULL,
    linetype = NULL
  ) +
  theme_minimal(base_size = 10) +
  theme(
    legend.position = "bottom",
    strip.text      = element_text(face = "bold")
  )


methodes <- c("BP(2,8)", "HP (λ=10)", "HP (λ=100)", "Diff. 1re")

comparaison_filtres <- bind_rows(
  lapply(methodes, function(m) {
    calcul_faits_stylises(df_cycles, m) %>%
      mutate(methode = m) %>%
      select(methode, variable, vol_rel, `corr(t)`, orientation)
  })
) %>%
  pivot_wider(
    names_from  = methode,
    values_from = c(vol_rel, `corr(t)`)
  )

print(comparaison_filtres, n = 15, width = Inf)




# ==============================================================================
# Graphique 1 : Séries transformées (df_trans)
# ==============================================================================
g1 <- df_trans %>%
  pivot_longer(
    cols      = -year,
    names_to  = "variable",
    values_to = "valeur"
  ) %>%
  ggplot(aes(x = year, y = valeur)) +
  geom_line(color = "#0072B2", linewidth = 0.8) +
  geom_point(color = "#0072B2", size = 1.0) +
  facet_wrap(~ variable, scales = "free_y", ncol = 3) +
  labs(
    title    = "Séries macroéconomiques du Niger (1990-2024)",
    subtitle = "100 x log pour les grandeurs en niveau, valeurs brutes pour les ratios et taux (%)",
    x        = NULL,
    y        = NULL
  ) +
  theme_minimal(base_size = 9.5) +
  theme(
    strip.text = element_text(face = "bold")
  )

ggsave("fig_series_trans.png", g1, width = 10, height = 11, dpi = 300)

# ==============================================================================
# Graphique 2 : Cycles BP(2,8) comparés au PIB réel
# ==============================================================================
pib_cycle <- df_cycles %>%
  filter(variable == "pib_reel") %>%
  select(year, pib_cycle = `BP(2,8)`)

g2 <- df_cycles %>%
  filter(variable != "pib_reel") %>%
  left_join(pib_cycle, by = "year") %>%
  ggplot(aes(x = year)) +
  geom_hline(yintercept = 0, color = "#999999", linewidth = 0.4) +
  geom_line(
    aes(y = pib_cycle, linetype = "PIB réel (réf.)"),
    color     = "#222222",
    linewidth = 0.6,
    na.rm     = TRUE
  ) +
  geom_line(
    aes(y = `BP(2,8)`, color = "Cycle BP(2,8)"),
    linewidth = 0.8,
    na.rm     = TRUE
  ) +
  facet_wrap(~ variable, scales = "free_y", ncol = 3) +
  scale_color_manual(values = c("Cycle BP(2,8)" = "#0072B2")) +
  scale_linetype_manual(values = c("PIB réel (réf.)" = "dashed")) +
  labs(
    title    = "Composantes cycliques BP(2,8) comparées au PIB réel (1993-2021)",
    x        = NULL,
    y        = "Écart cyclique",
    color    = NULL,
    linetype = NULL
  ) +
  theme_minimal(base_size = 9.5) +
  theme(
    legend.position = "bottom",
    strip.text      = element_text(face = "bold")
  )

ggsave("fig_cycles_bp.png", g2, width = 10, height = 11, dpi = 300)

# ==============================================================================
# Graphique 3 : Comparaison des 4 filtres sur le PIB réel
# ==============================================================================
g3 <- df_cycles %>%
  filter(variable == "pib_reel") %>%
  pivot_longer(
    cols      = c(`BP(2,8)`, `HP (λ=10)`, `HP (λ=100)`, `Diff. 1re`),
    names_to  = "methode",
    values_to = "cycle"
  ) %>%
  ggplot(aes(x = year, y = cycle, color = methode, linetype = methode)) +
  geom_hline(yintercept = 0, color = "#666666", linewidth = 0.4) +
  geom_line(linewidth = 0.85, na.rm = TRUE) +
  scale_color_manual(
    values = c(
      "BP(2,8)"    = "#0072B2",
      "HP (λ=10)"  = "#009E73",
      "HP (λ=100)" = "#D55E00",
      "Diff. 1re"  = "#999999"
    )
  ) +
  labs(
    title    = "Cycle du PIB réel du Niger selon 4 méthodes de détendance (1990-2024)",
    x        = NULL,
    y        = "Composante cyclique (%)",
    color    = "Méthode",
    linetype = "Méthode"
  ) +
  theme_minimal(base_size = 10) +
  theme(
    legend.position = "bottom"
  )

ggsave("fig_comp_pib.png", g3, width = 9.5, height = 5, dpi = 300)


