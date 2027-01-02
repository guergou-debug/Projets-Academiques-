% =========================================================================
% MODELE RBC FERME DE REFERENCE - FRANCE (1980Q1 - 2019Q4)
% Cours : Modelisation economique en DSGE
% Cadre : King, Plosser et Rebelo (1988) / King et Rebelo (1999)
% Resolution : Approximation ordre 1, Dynare 7.2 / GNU Octave
% =========================================================================

% -------------------------------------------------------------------------
% 1. Declaration des variables et des parametres
% -------------------------------------------------------------------------
% Variables structurales (8) : niveaux
var y c i k n w r a
% Variables de reporting (8) : logarithmes (pour comparaison log-HP)
    ly lc li lk lh lw lprod la;

% Choc exogene (1) : innovation technologique
varexo e;

% Parametres structurels (6)
parameters betta alpha delta theta rho_a sigma_a;

% -------------------------------------------------------------------------
% 2. Calibration (Etape 3 - Reference France 1980Q1-2019Q4)
% -------------------------------------------------------------------------
betta   = 0.99;      % Facteur d'escompte trimestriel
alpha   = 0.30;      % Part du capital (coherente donnees FR + I/Y)
delta   = 0.025;     % Taux de depreciation trimestriel du capital
rho_a   = 0.9906;    % Persistance AR(1) PTF FR (residus de Solow lineaires)
sigma_a = 0.00530;   % Ecart-type de l'innovation PTF FR (0.530 %)

% Calcul exact de theta pour normaliser n* = 1/3 a l'etat stationnaire
tmp_n_target = 1/3;
tmp_r_ss     = 1/betta - 1 + delta;
tmp_c_y_ss   = 1 - alpha * delta / tmp_r_ss;
theta        = (1 - alpha) / tmp_c_y_ss * (1 - tmp_n_target) / tmp_n_target;

% -------------------------------------------------------------------------
% 3. Equations du modele (8 structurales + 8 identites log)
%    Convention Dynare : k(-1) est le capital productif en t
% -------------------------------------------------------------------------
model;
    % (1) Equation d'Euler (arbitrage intertemporel consommation/epargne)
    1/c = betta * (1/c(+1)) * (1 + r(+1) - delta);

    % (2) Offre de travail (arbitrage intratemporel consommation/loisir)
    theta / (1 - n) = w / c;

    % (3) Fonction de production Cobb-Douglas
    y = a * k(-1)^alpha * n^(1 - alpha);

    % (4) Demande de travail (salaire reel = productivite marginale)
    w = (1 - alpha) * y / n;

    % (5) Demande de capital (loyer reel = productivite marginale)
    r = alpha * y / k(-1);

    % (6) Loi d'accumulation du capital physique
    k = (1 - delta) * k(-1) + i;

    % (7) Equilibre sur le marche des biens et services
    y = c + i;

    % (8) Processus stochastique AR(1) de la productivite totale des facteurs
    log(a) = rho_a * log(a(-1)) + e;

    % Identites logarithmiques pour extraction des moments log-HP
    ly    = log(y);
    lc    = log(c);
    li    = log(i);
    lk    = log(k);
    lh    = log(n);
    lw    = log(w);
    lprod = log(y / n);
    la    = log(a);
end;

% -------------------------------------------------------------------------
% 4. Etat stationnaire analytique exact (Etape 2)
% -------------------------------------------------------------------------
steady_state_model;
    a     = 1;
    r     = 1/betta - 1 + delta;
    w     = (1 - alpha) * (alpha / r)^(alpha / (1 - alpha));
    n     = (1 - alpha) / (1 - alpha + theta * (1 - alpha * delta / r));
    y     = (alpha / r)^(alpha / (1 - alpha)) * n;
    k     = (alpha / r) * y;
    i     = delta * k;
    c     = y - i;

    ly    = log(y);
    lc    = log(c);
    li    = log(i);
    lk    = log(k);
    lh    = log(n);
    lw    = log(w);
    lprod = log(y / n);
    la    = log(a);
end;

% -------------------------------------------------------------------------
% 5. Specification du choc stochastique
% -------------------------------------------------------------------------
shocks;
    var e; stderr sigma_a;
end;

% -------------------------------------------------------------------------
% 6. Verification de l'equilibre et simulation stochastique (ordre 1)
% -------------------------------------------------------------------------
steady;
resid;
check;

stoch_simul(order=1, irf=40, hp_filter=1600, nograph) ly lc li lk lh lw lprod r a;