#ifndef LIVE2D_CORE_H
#define LIVE2D_CORE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct Live2DHandle Live2DHandle;

Live2DHandle* live2d_load_model(
    const char* model3_json_path,
    uint32_t max_texture_dim,
    char* err_buf,
    size_t err_buf_len
);

void live2d_destroy(Live2DHandle* handle);

void live2d_update(Live2DHandle* handle, float dt);

void live2d_render(
    Live2DHandle* handle,
    uint8_t* out_rgba,
    uint32_t width,
    uint32_t height,
    float scale,
    float offset_x,
    float offset_y
);

void live2d_set_look_at(Live2DHandle* handle, float x, float y);
void live2d_set_tilt(Live2DHandle* handle, float roll, float pitch);
void live2d_trigger_tap(Live2DHandle* handle, float norm_x, float norm_y);
void live2d_trigger_head_pat(Live2DHandle* handle, float intensity);
void live2d_trigger_shake(Live2DHandle* handle);
void live2d_trigger_blink(Live2DHandle* handle);
void live2d_set_auto_idle(Live2DHandle* handle, bool enabled);
void live2d_set_mood(Live2DHandle* handle, uint32_t mood_id);

uint32_t live2d_expression_count(const Live2DHandle* handle);
size_t live2d_expression_name(
    const Live2DHandle* handle,
    uint32_t index,
    char* buf,
    size_t buf_len
);
bool live2d_set_expression(Live2DHandle* handle, int32_t index);
bool live2d_toggle_expression(Live2DHandle* handle, int32_t index);

uint32_t live2d_motion_group_count(const Live2DHandle* handle);
size_t live2d_motion_group_name(
    const Live2DHandle* handle,
    uint32_t index,
    char* buf,
    size_t buf_len
);
bool live2d_play_motion_group(Live2DHandle* handle, uint32_t group_index);
bool live2d_play_random_motion(Live2DHandle* handle);

size_t live2d_hit_test(
    const Live2DHandle* handle,
    float norm_x,
    float norm_y,
    float scale,
    float offset_x,
    float offset_y,
    char* buf,
    size_t buf_len
);

#ifdef __cplusplus
}
#endif

#endif /* LIVE2D_CORE_H */
