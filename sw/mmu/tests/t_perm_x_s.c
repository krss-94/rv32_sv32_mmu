/* Permission matrix: all 16 (R,W,X,U) leaf combinations (A=D=1) for fetch in S-mode,
 * compared with the spec model (reserved R=0,W=1 and pointer-at-leaf included), SUM=0, MXR=0. A faulting access must leave rd / memory unchanged. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); map_ucode(); enable_paging(1);
    int bad = perm_sweep(2, 1, 0, 0);
    CHECK(bad == 0);
    T_DONE("t_perm_x_s");
}
// SPDX-License-Identifier: Apache-2.0
