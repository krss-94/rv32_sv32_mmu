#ifndef _STRING_SHIM_H
#define _STRING_SHIM_H
char *strcpy(char *d, const char *s);
int strcmp(const char *a, const char *b);
unsigned int strlen(const char *s);
void *memcpy(void *d, const void *s, unsigned int n);
void *memset(void *d, int c, unsigned int n);
#endif
