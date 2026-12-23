// Local modification: bounded, on-demand self-check for an external loopback tunnel.
#ifndef SKY_LOOP_CHECK_H
#define SKY_LOOP_CHECK_H

#ifdef __cplusplus
extern "C" {
#endif

// 0: verified, 1: wrong route, 2: not reflected, 3: system error.
// Call off the main thread. No payloads, identifiers or credentials are sent.
int SkyLoopCheck(void);

#ifdef __cplusplus
}
#endif
#endif
