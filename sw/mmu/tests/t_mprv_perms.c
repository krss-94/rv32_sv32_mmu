/* MPRV permission matrix: for MPP in {U,S}, SUM, MXR and all 16 (R,W,X,U) leaves, MPRV loads/stores must agree with the spec model. */
#include "../tl.h"
void s_main(void) {
    tl_setup(); enable_paging(1);
    for (uint32_t m = 0; m < 16; m++) {
        uint32_t f = PTE_FLAGS(m & 1, (m >> 1) & 1, (m >> 2) & 1, (m >> 3) & 1);
        map_4k(TV(0), DP(0), f); sfence_va(TV(0));
        for (int mode = 0; mode < 2; mode++)
            for (int sum = 0; sum < 2; sum++)
                for (int mxr = 0; mxr < 2; mxr++) {
                    uint32_t c, t, v;
                    csr_sstatus_clr(SSTATUS_SUM | SSTATUS_MXR);
                    if (sum) csr_sstatus_set(SSTATUS_SUM);
                    if (mxr) csr_sstatus_set(SSTATUS_MXR);
                    W32(DP(0)) = 0x11110000u + m;
                    v = mprv_ld(TV(0), mode, &c, &t);
                    if (tl_allowed(0, mode, f, sum, mxr)) CHECK(c == 0xffffffffu && v == 0x11110000u + m);
                    else CHECK(c == 13 && t == TV(0) && v == 0xdead0000u);
                    if (!mxr) {
                        mprv_st(TV(0), mode, 0x22220000u + m, &c, &t);
                        if (tl_allowed(1, mode, f, sum, 0)) CHECK(c == 0xffffffffu && W32(DP(0)) == 0x22220000u + m);
                        else CHECK(c == 15 && t == TV(0) && W32(DP(0)) == 0x11110000u + m);
                    }
                }
    }
    csr_sstatus_clr(SSTATUS_SUM | SSTATUS_MXR);
    T_DONE("t_mprv_perms");
}
// SPDX-License-Identifier: Apache-2.0
