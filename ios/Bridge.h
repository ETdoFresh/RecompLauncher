#include <stdbool.h>
void start_app(void);
void rl_complete(void *context, bool success);
#include <stddef.h>
void rl_response(void *context, const void *data, size_t length);
