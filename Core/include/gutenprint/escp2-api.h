/*
 * escp2-api.h — TirageRIP additions to the escp2 driver's public surface.
 * Copyright 2026 Richard Boutwell. GPL-2.0-or-later.
 */
#ifndef GUTENPRINT_ESCP2_API_H
#define GUTENPRINT_ESCP2_API_H

#include <gutenprint/vars.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Dot-mode triple of the currently selected Resolution of an escp2 printer:
 * bits per pixel (1 or 2), the ESC ( e ink/dot-size code, and the drop-size
 * table (up to 3 relative sizes). Returns 0 on success, -1 if the driver or
 * resolution is not set/known. The values define what a raw 16-bit value
 * means physically, so curve sets record them.
 */
/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only
 * Resolution coverage factor for normalized imported ink curves.
 * Paper/color corrections are excluded: those belong to the profile. */
extern int virage_escp2_get_mode_density(const stp_vars_t *,double *);
extern int stp_escp2_get_mode_info(const stp_vars_t *v, int *bits, int *ink_type,
				   int *ndrops, double drops[3]);

#ifdef __cplusplus
}
#endif

#endif /* GUTENPRINT_ESCP2_API_H */
