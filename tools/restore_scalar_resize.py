p = r'D:\TokenVector.Vision\src\tokenvector\vision_fused.tkv'
t = open(p, encoding='utf-8', newline='').read()
start = t.index('    # 2026-11-30: parallel rows.')
end = t.index('    return target', start)
loop = '''    for y in range(dst_h):
        src_y = (float(y) + 0.5) * scale_y - 0.5
        y0 = clamp_i32(int(floor(src_y)), 0, src_h - 1)
        y1 = clamp_i32(y0 + 1, 0, src_h - 1)
        ay = src_y - float(y0)
        w0 = 1.0 - ay
        w1 = ay
        src_base0 = buf_row_base(input.stride_elems, input.origin_x, input.origin_y, channels, y0)
        src_base1 = buf_row_base(input.stride_elems, input.origin_x, input.origin_y, channels, y1)
        dst_row_offset = y * dst_w
        for x in range(dst_w):
            off0 = off0_table[x]
            off1 = off1_table[x]
            ax0 = ax0_table[x]
            ax = ax1_table[x]
            w00 = w0 * ax0
            w10 = w0 * ax
            w01 = w1 * ax0
            w11 = w1 * ax
            p00 = src[src_base0 + off0] * w00
            p10 = src[src_base0 + off1] * w10
            p01 = src[src_base1 + off0] * w01
            p11 = src[src_base1 + off1] * w11
            r_raw = p00 + p10
            r_raw = r_raw + p01
            r_raw = r_raw + p11
            r_norm = r_raw * scale0 - bias0
            p00g = src[src_base0 + off0 + 1] * w00
            p10g = src[src_base0 + off1 + 1] * w10
            p01g = src[src_base1 + off0 + 1] * w01
            p11g = src[src_base1 + off1 + 1] * w11
            g_raw = p00g + p10g
            g_raw = g_raw + p01g
            g_raw = g_raw + p11g
            g_norm = g_raw * scale1 - bias1
            p00b = src[src_base0 + off0 + 2] * w00
            p10b = src[src_base0 + off1 + 2] * w10
            p01b = src[src_base1 + off0 + 2] * w01
            p11b = src[src_base1 + off1 + 2] * w11
            b_raw = p00b + p10b
            b_raw = b_raw + p01b
            b_raw = b_raw + p11b
            b_norm = b_raw * scale2 - bias2
            dst_idx = dst_row_offset + x
            dst[plane0 + dst_idx] = r_norm
            dst[plane1 + dst_idx] = g_norm
            dst[plane2 + dst_idx] = b_norm
'''
t = t[:start] + loop + t[end:]
open(p, 'w', encoding='utf-8', newline='').write(t)
m = r'D:\TokenVector.Vision\src\tokenvector\ds_gop.txt'
d = open(m, encoding='utf-8').read().replace('vision_fused_parallel.tkv\n', '')
open(m, 'w', encoding='utf-8', newline='').write(d)
print('restored scalar resize')
