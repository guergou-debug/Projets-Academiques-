from pathlib import Path
import pandas as pd
import matplotlib.pyplot as plt

# Recherche automatique du CSV (indépendamment du dossier d'exécution)
candidates = [
    Path("model/rbc_france_irfs.csv"),
    Path("rbc_france_irfs.csv"),
    Path(__file__).resolve().parent.parent / "model" / "rbc_france_irfs.csv",
    Path(__file__).resolve().parents[2] / "model" / "rbc_france_irfs.csv",
]
csv_path = next((p for p in candidates if p.exists()), None)
if csv_path is None:
    raise FileNotFoundError("rbc_france_irfs.csv introuvable. Vérifie le chemin du dossier model/.")

df = pd.read_csv(csv_path)
out_dir = csv_path.resolve().parent.parent / "figures"
out_dir.mkdir(parents=True, exist_ok=True)

panels = [
    ("ly_e", "Production (Y)", 100.0, "Écart (%)", "#1b4f72"),
    ("lc_e", "Consommation (C)", 100.0, "Écart (%)", "#117864"),
    ("li_e", "Investissement (I)", 100.0, "Écart (%)", "#b03a2e"),
    ("lk_e", "Capital (K)", 100.0, "Écart (%)", "#6c3483"),
    ("lh_e", "Heures travaillées (N)", 100.0, "Écart (%)", "#af601a"),
    ("lw_e", "Salaire réel / prod. (w = Y/N)", 100.0, "Écart (%)", "#2874a6"),
    ("r_e", "Loyer réel du capital (r)", 10000.0, "Points de base", "#7d6608"),
    ("a_e", "Productivité totale (A)", 100.0, "Écart (%)", "#424949"),
]

fig, axes = plt.subplots(2, 4, figsize=(15, 7.2), sharex=True)
fig.suptitle(
    "Réponses impulsionnelles à un choc positif de PTF (+1 écart-type, σ_A = 0,530 %)",
    fontsize=13, fontweight="bold", y=0.98
)

for ax, (col, title, scale, ylabel, color) in zip(axes.flat, panels):
    y = df[col] * scale
    ax.plot(df["horizon"], y, color=color, linewidth=2.1)
    ax.axhline(0.0, color="#666666", linestyle="--", linewidth=0.9)
    ax.fill_between(df["horizon"], 0.0, y, color=color, alpha=0.08)
    ax.set_title(title, fontsize=10.5, fontweight="bold")
    ax.set_ylabel(ylabel, fontsize=9)
    ax.set_xlim(1, df["horizon"].max())
    ax.grid(True, linestyle=":", linewidth=0.6, alpha=0.6)
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)

for ax in axes[1, :]:
    ax.set_xlabel("Trimestres", fontsize=9.5)

plt.tight_layout(rect=[0, 0, 1, 0.94])
png_path = out_dir / "irf_rbc_france.png"
pdf_path = out_dir / "irf_rbc_france.pdf"
fig.savefig(png_path, dpi=300, bbox_inches="tight")
fig.savefig(pdf_path, bbox_inches="tight")
plt.show()
print(f"Graphiques enregistrés : {png_path} et {pdf_path}")