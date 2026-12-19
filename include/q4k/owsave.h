/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Quest for the King -- writing OW-SAVE without losing the old one
   (src/lib/ow_save.s): ow_save_begin(), then OW-TEMP written on a channel
   of the caller's (ow_temp_name is its name), closed, and then
   ow_save_end(1 if the write went well), which checks the drive's status
   and puts OW-TEMP in OW-SAVE's place. Nonzero if the game is saved. */

#ifndef Q4K_OWSAVE_H
#define Q4K_OWSAVE_H

extern const char ow_scratch_temp[];
#define ow_temp_name (ow_scratch_temp + 2)  /* "OW-TEMP,P,W" */

void ow_save_begin(void);
unsigned char __fastcall__ ow_save_end(unsigned char wrote);

#endif /* Q4K_OWSAVE_H */
