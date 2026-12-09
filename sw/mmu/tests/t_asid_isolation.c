/* ASID tagging: two roots with different ASIDs map the same VAs differently; satp writes alone (no sfence) switch between them. */
#include "../tl.h"
static void sw(int r, uint32_t asid) { csr_satp_w(satp_of(r, asid)); }
void s_main(void) {
    tl_init(); pt_init(); pt_use(0); build_identity_map(); pt_use(1); build_identity_map();
    pt_use(0); map_4k(TV(0), DP(0), F_RWAD); map_4k(CV, (uint32_t)pg_a, F_RXAD); map_4k(TV(1), DP(2), F_RWAD);
    pt_use(1); map_4k(TV(0), DP(1), F_RWAD); map_4k(CV, (uint32_t)pg_b, F_RXAD);
    W32(DP(0)) = 0xA0; W32(DP(1)) = 0xB1; W32(DP(2)) = 0xC2;
    sw(0, 1); sfence_all();
    CHECK(W32(TV(0)) == 0xA0 && callv(CV, 0, 0) == 0xA);
    sw(1, 2);
    CHECK(W32(TV(0)) == 0xB1 && callv(CV, 0, 0) == 0xB);
    for (int k = 0; k < 8; k++) {                              /* ping-pong without any sfence */
        sw(k & 1, (k & 1) ? 2 : 1);
        CHECK(W32(TV(0)) == ((k & 1) ? 0xB1u : 0xA0u));
        CHECK(callv(CV, 0, 0) == ((k & 1) ? 0xBu : 0xAu));
    }
    sw(1, 2); W32(TV(0)) = 0xB2;                               /* a store lands in the right physical page */
    sw(0, 1);
    CHECK(W32(DP(0)) == 0xA0 && W32(TV(0)) == 0xA0 && W32(DP(1)) == 0xB2);
    static const uint32_t asids[3][2] = { { 0, 0x1ff }, { 0x155, 0x0aa }, { 0x1fe, 1 } };   /* extreme / bit-pattern ASIDs */
    for (int i = 0; i < 3; i++) {
        sfence_all();                                          /* ASIDs are reused across roots here: spec requires a flush */
        sw(0, asids[i][0]); CHECK(W32(TV(0)) == 0xA0 && callv(CV, 0, 0) == 0xA);
        sw(1, asids[i][1]); CHECK(W32(TV(0)) == 0xB2 && callv(CV, 0, 0) == 0xB);
        sw(0, asids[i][0]); CHECK(W32(TV(0)) == 0xA0);
    }
    sw(0, 1);                                                  /* leak check: TV(1) exists only in root 0 / ASID 1 */
    CHECK(W32(TV(1)) == 0xC2);
    sw(1, 2);
    CHECK(probe(0, TV(1)) == 13);
    CHECK(probe(1, TV(1)) == 15 && W32(DP(2)) == 0xC2);
    sw(0, 1);
    CHECK(W32(TV(1)) == 0xC2);
    T_DONE("t_asid_isolation");
}
// SPDX-License-Identifier: Apache-2.0
