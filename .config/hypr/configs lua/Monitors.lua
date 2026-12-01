hl.monitor({
    output   = "desc:Huawei Technologies Co. Inc. ZQE-CBA 0xC080F622",
    mode     = "highrr",
    position = "0x0",   -- figé : le Xeneon (440x1440) suppose ce moniteur à 0,0
    scale    = 1,
    bitdepth = 8,   -- 10 bits : effectif depuis Hyprland 0.57.1 (max_bpc) → lenteurs et bugs d’affichage XWayland (Bambu, MTGA)
    cm       = "srgb",
})
