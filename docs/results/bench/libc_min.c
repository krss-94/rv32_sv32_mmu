/* minimal freestanding libc for the benchmarks (no libc dependency) */
typedef unsigned int size_t_;
void *memcpy(void *d, const void *s, unsigned int n){ unsigned char *dd=d; const unsigned char *ss=s; while(n--) *dd++=*ss++; return d; }
void *memmove(void *d, const void *s, unsigned int n){ unsigned char *dd=d; const unsigned char *ss=s; if(dd<ss) while(n--) *dd++=*ss++; else { dd+=n; ss+=n; while(n--) *--dd=*--ss; } return d; }
void *memset(void *d, int c, unsigned int n){ unsigned char *dd=d; while(n--) *dd++=(unsigned char)c; return d; }
int memcmp(const void *a, const void *b, unsigned int n){ const unsigned char *x=a,*y=b; while(n--){ if(*x!=*y) return *x-*y; x++; y++; } return 0; }
unsigned int strlen(const char *s){ unsigned int n=0; while(s[n]) n++; return n; }
char *strcpy(char *d, const char *s){ char *r=d; while((*d++=*s++)); return r; }
int strcmp(const char *a, const char *b){ while(*a && *a==*b){a++;b++;} return (unsigned char)*a-(unsigned char)*b; }
