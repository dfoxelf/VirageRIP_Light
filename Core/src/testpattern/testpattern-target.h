/* SPDX-FileCopyrightText: 2026 Alexander Eichhorn
 * SPDX-License-Identifier: GPL-3.0-only */
#ifndef VIRAGE_TESTPATTERN_TARGET_H
#define VIRAGE_TESTPATTERN_TARGET_H
void tp_target_reset(void);
int tp_target_info(const char *key,const char *value);
int tp_target_enabled(void);
const char *tp_target_error(void);
int tp_target_select(const char *type);
int tp_target_option(const char *key,double value,double unit_mm);
int tp_target_page(double width,double height,double unit_mm);
int tp_target_shape(int kind,int channel,double x,double y,double w,double h,double a,double b,double unit_mm);
int tp_target_text(int channel,double x,double y,double scale,const char *value,double unit_mm);
int tp_target_finish(const char *output);
int tp_target_cli(int argc,char **argv);
#endif
