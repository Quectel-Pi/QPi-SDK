/*
 * ============================================================
 *  Quectel M2 (RK3576) V4L2 摄像头采集示例
 * ------------------------------------------------------------
 *  功能: 从 V4L2 采集节点抓取指定帧数，支持 NV12/NV12M 和单/多平面采集
 *  预期现象: 从 MIPI 的 ISP 主采集节点读取已处理的帧，默认保存 PNG 和 .txt 元数据
 * ============================================================
 *  注意: 使用已确认且未占用的采集节点；--output nv12 保留原始帧，不会实时预览
 */

#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <getopt.h>
#include <libswscale/swscale.h>
#include <linux/videodev2.h>
#include <png.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#define VIDEO_DEV "{{VIDEO_DEV}}"
#define WIDTH {{WIDTH}}
#define HEIGHT {{HEIGHT}}
#define FRAMES {{FRAMES}}

struct mapped_plane {
    void *data;
    size_t length;
};

struct mapped_buffer {
    struct mapped_plane planes[VIDEO_MAX_PLANES];
};

static volatile sig_atomic_t cancelled;

static void cancel_capture(int signal_number)
{
    (void)signal_number;
    cancelled = 1;
}

static int xioctl(int fd, unsigned long request, void *argument)
{
    int result;
    do {
        result = ioctl(fd, request, argument);
    } while (result < 0 && errno == EINTR && !cancelled);
    return result;
}

static int64_t monotonic_ms(void)
{
    struct timespec now;
    if (clock_gettime(CLOCK_MONOTONIC, &now) < 0)
        return -1;
    return (int64_t)now.tv_sec * 1000 + now.tv_nsec / 1000000;
}

static int wait_frame(int fd, int timeout_ms)
{
    int64_t start = monotonic_ms();
    if (start < 0)
        return -1;
    while (!cancelled) {
        int64_t now = monotonic_ms();
        if (now < 0)
            return -1;
        int64_t remaining = timeout_ms - (now - start);
        if (remaining <= 0) { errno = ETIMEDOUT; return -1; }
        struct pollfd descriptor = { .fd = fd, .events = POLLIN };
        int result = poll(&descriptor, 1, remaining > 100 ? 100 : (int)remaining);
        if (result < 0 && errno == EINTR)
            continue;
        if (result < 0)
            return -1;
        if (descriptor.revents & (POLLERR | POLLHUP | POLLNVAL)) {
            errno = EIO; return -1;
        }
        if (descriptor.revents & POLLIN)
            return 0;
    }
    errno = ECANCELED;
    return -1;
}

static int parse_number(const char *text, int maximum)
{
    char *end;
    errno = 0;
    long value = strtol(text, &end, 10);
    if (errno || end == text || *end || value < 1 || value > maximum)
        return -1;
    return (int)value;
}

static int rows_fit(size_t available, unsigned width, unsigned rows, unsigned stride)
{
    return stride >= width && available >= width && rows &&
           rows - 1 <= (available - width) / stride;
}

static int write_rows(FILE *file, const unsigned char *data,
                      unsigned width, unsigned rows, unsigned stride)
{
    for (unsigned row = 0; row < rows; ++row)
        if (fwrite(data + (size_t)row * stride, 1, width, file) != width)
            return -1;
    return 0;
}

static int write_png(FILE *file, const unsigned char *y, const unsigned char *uv,
                     unsigned width, unsigned height, unsigned y_stride,
                     unsigned uv_stride, unsigned encoding, unsigned quantization)
{
    int matrix;
    switch (encoding) {
    case V4L2_YCBCR_ENC_601: matrix = SWS_CS_ITU601; break;
    case V4L2_YCBCR_ENC_709: matrix = SWS_CS_ITU709; break;
    case V4L2_YCBCR_ENC_BT2020: matrix = SWS_CS_BT2020; break;
    case V4L2_YCBCR_ENC_SMPTE240M: matrix = SWS_CS_SMPTE240M; break;
    default:
        fprintf(stderr, "Unsupported PNG source YCbCr encoding: %u\n", encoding);
        errno = EINVAL;
        return -1;
    }

    size_t pixels = (size_t)width * height;
    unsigned char *nv12 = calloc(1, pixels * 3 / 2 + 64);
    unsigned char *rgb = malloc(pixels * 3 + 64);
    struct SwsContext *converter = sws_getContext(width, height, AV_PIX_FMT_NV12,
                                                  width, height, AV_PIX_FMT_RGB24,
                                                  SWS_BILINEAR, NULL, NULL, NULL);
    int result = -1;
    if (!nv12 || !rgb || !converter) {
        errno = ENOMEM;
        goto done;
    }
    const int *coefficients = sws_getCoefficients(matrix);
    if (sws_setColorspaceDetails(converter, coefficients,
                                 quantization == V4L2_QUANTIZATION_FULL_RANGE,
                                 coefficients, 1, 0, 1 << 16, 1 << 16) < 0) {
        errno = EINVAL;
        goto done;
    }
    /* Provide padding for libswscale without reading beyond the mapped planes. */
    for (unsigned row = 0; row < height; ++row)
        memcpy(nv12 + (size_t)row * width, y + (size_t)row * y_stride, width);
    for (unsigned row = 0; row < height / 2; ++row)
        memcpy(nv12 + pixels + (size_t)row * width, uv + (size_t)row * uv_stride, width);
    const uint8_t *src[4] = {nv12, nv12 + pixels};
    uint8_t *dst[4] = {rgb};
    const int src_stride[4] = {(int)width, (int)width};
    const int dst_stride[4] = {(int)width * 3};
    if (sws_scale(converter, src, src_stride, 0, height, dst, dst_stride) != (int)height) {
        errno = EIO;
        goto done;
    }
    png_image image = { .version = PNG_IMAGE_VERSION, .width = width,
                        .height = height, .format = PNG_FORMAT_RGB };
    if (png_image_write_to_stdio(&image, file, 0, rgb, 0, NULL)) {
        result = 0;
    } else {
        fprintf(stderr, "PNG encoder: %s\n", image.message);
        errno = EIO;
    }
    png_image_free(&image);
done:
    sws_freeContext(converter);
    free(rgb);
    free(nv12);
    return result;
}

static int save_frame(const char *directory, unsigned frame_number,
                      unsigned width, unsigned height, uint32_t fourcc,
                      int raw_output, unsigned encoding, unsigned quantization,
                      const unsigned strides[VIDEO_MAX_PLANES], unsigned plane_count,
                      const struct mapped_buffer *mapping,
                      const struct v4l2_buffer *buffer,
                      const struct v4l2_plane planes[VIDEO_MAX_PLANES])
{
    const unsigned char *data[VIDEO_MAX_PLANES];
    size_t available[VIDEO_MAX_PLANES];
    for (unsigned plane = 0; plane < plane_count; ++plane) {
        size_t used = buffer->type == V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE
                          ? planes[plane].bytesused : buffer->bytesused;
        size_t offset = buffer->type == V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE
                            ? planes[plane].data_offset : 0;
        if (used > mapping->planes[plane].length || offset > used) {
            errno = EINVAL; return -1;
        }
        data[plane] = (const unsigned char *)mapping->planes[plane].data + offset;
        available[plane] = used - offset;
    }
    size_t uv_offset = plane_count == 1 ? (size_t)strides[0] * height : 0;
    unsigned uv_plane = plane_count == 1 ? 0 : 1;
    if (!rows_fit(available[0], width, height, strides[0]) ||
        uv_offset > available[uv_plane] ||
        !rows_fit(available[uv_plane] - uv_offset, width, height / 2, strides[uv_plane])) {
        errno = EINVAL; return -1;
    }
    const unsigned char *uv = data[uv_plane] + uv_offset;
    char image_path[1024], metadata_path[1024];
    if (snprintf(image_path, sizeof(image_path), "%s/frame%u.%s", directory,
                 frame_number, raw_output ? "nv12" : "png") >= (int)sizeof(image_path) ||
        snprintf(metadata_path, sizeof(metadata_path), "%s/frame%u.txt", directory,
                 frame_number) >= (int)sizeof(metadata_path)) {
        errno = ENAMETOOLONG; return -1;
    }
    int image_fd = open(image_path, O_WRONLY | O_CREAT | O_EXCL, 0600);
    if (image_fd < 0)
        return -1;
    FILE *image = fdopen(image_fd, "wb");
    if (!image) { close(image_fd); unlink(image_path); return -1; }
    int result;
    if (raw_output) {
        result = write_rows(image, data[0], width, height, strides[0]);
        if (result == 0)
            result = write_rows(image, uv, width, height / 2, strides[uv_plane]);
    } else {
        result = write_png(image, data[0], uv, width, height, strides[0],
                           strides[uv_plane], encoding, quantization);
    }
    if (fclose(image) != 0)
        result = -1;
    if (result < 0) { unlink(image_path); return -1; }
    int metadata_fd = open(metadata_path, O_WRONLY | O_CREAT | O_EXCL, 0600);
    if (metadata_fd < 0) { unlink(image_path); return -1; }
    FILE *metadata = fdopen(metadata_fd, "w");
    if (!metadata) {
        close(metadata_fd); unlink(metadata_path); unlink(image_path); return -1;
    }
    result = fprintf(metadata,
                     "width=%u\nheight=%u\nsource_fourcc=%c%c%c%c\n"
                     "source_planes=%u\nsource_stride_y=%u\nsource_stride_uv=%u\n"
                     "source_ycbcr_encoding=%u\nsource_quantization=%u\n"
                     "output_format=%s\n",
                     width, height, fourcc & 255, (fourcc >> 8) & 255,
                     (fourcc >> 16) & 255, (fourcc >> 24) & 255,
                     plane_count, strides[0], strides[uv_plane], encoding, quantization,
                     raw_output ? "NV12" : "PNG") < 0 ? -1 : 0;
    if (result == 0 && raw_output && fprintf(metadata, "output_stride=%u\n", width) < 0)
        result = -1;
    if (result == 0 && fprintf(metadata,
                     "sequence=%u\n"
                     "timestamp_sec=%ld\ntimestamp_usec=%ld\nv4l2_flags=0x%x\n",
                     buffer->sequence, (long)buffer->timestamp.tv_sec,
                     (long)buffer->timestamp.tv_usec, buffer->flags) < 0)
        result = -1;
    if (fclose(metadata) != 0)
        result = -1;
    if (result < 0) { unlink(metadata_path); unlink(image_path); return -1; }
    printf("saved: %s metadata=%s\n", image_path, metadata_path);
    return 0;
}

static void print_help(FILE *stream, const char *program)
{
    fprintf(stream,
            "Usage: %s --device /dev/videoN [options]\n\n"
            "  --device PATH       V4L2 capture node (for MIPI, select rkisp_mainpath).\n"
            "                      Configured default: %s\n"
            "  --width W           Requested even width, 2..8192 (default: %d).\n"
            "  --height H          Requested even height, 2..8192 (default: %d).\n"
            "  --format FORMAT     Capture format: nv12 (default) or nv12m (fourcc NM12).\n"
            "  --frames N          Number of frames, 1..60 (default: %d).\n"
            "  --timeout-ms MS     Frame wait timeout, 1..15000 (default: 3000).\n"
            "  --output FORMAT     File format: png (default) or nv12 (raw).\n"
            "  --output-dir DIR    Existing writable directory (default: current directory).\n"
            "  -h, --help          Show this help and exit without opening a device.\n\n"
            "Find your capture node and supported formats first:\n"
            "  v4l2-ctl --list-devices\n"
            "  v4l2-ctl -d /dev/video33 --list-formats-ext\n\n"
            "Example: capture one 1080p PNG. Replace /dev/video33 with your actual node:\n"
            "  out=$(mktemp -d /tmp/camera-demo.XXXXXXXX)\n"
            "  %s --device /dev/video33 --format nv12m --width 1920 --height 1080 --output-dir \"$out\"\n\n"
            "Saves frame0.png (or frame0.nv12) and frame0.txt. Existing files are not overwritten.\n",
            program, *VIDEO_DEV ? VIDEO_DEV : "none; pass --device", WIDTH, HEIGHT, FRAMES,
            program);
}

int main(int argc, char **argv)
{
    const char *device = VIDEO_DEV, *directory = ".";
    int width = WIDTH, height = HEIGHT, frames = FRAMES, timeout_ms = 3000;
    int raw_output = 0;
    uint32_t requested_format = V4L2_PIX_FMT_NV12;
    const struct option options[] = {
        { "device", required_argument, NULL, 'd' },
        { "width", required_argument, NULL, 'w' },
        { "height", required_argument, NULL, 'H' },
        { "frames", required_argument, NULL, 'n' },
        { "timeout-ms", required_argument, NULL, 't' },
        { "output-dir", required_argument, NULL, 'o' },
        { "format", required_argument, NULL, 'f' },
        { "output", required_argument, NULL, 'p' },
        { "help", no_argument, NULL, 'h' },
        { NULL, 0, NULL, 0 }
    };
    int option;
    opterr = 0;
    while ((option = getopt_long(argc, argv, "h", options, NULL)) != -1) {
        switch (option) {
        case 'd': device = optarg; break;
        case 'w': width = parse_number(optarg, 8192); break;
        case 'H': height = parse_number(optarg, 8192); break;
        case 'n': frames = parse_number(optarg, 60); break;
        case 't': timeout_ms = parse_number(optarg, 15000); break;
        case 'o': directory = optarg; break;
        case 'p':
            if (!strcmp(optarg, "png")) raw_output = 0;
            else if (!strcmp(optarg, "nv12")) raw_output = 1;
            else { fprintf(stderr, "output must be png or nv12\n"); return 1; }
            break;
        case 'f':
            if (!strcmp(optarg, "nv12")) requested_format = V4L2_PIX_FMT_NV12;
            else if (!strcmp(optarg, "nv12m")) requested_format = V4L2_PIX_FMT_NV12M;
            else { fprintf(stderr, "format must be nv12 or nv12m\n"); return 1; }
            break;
        case 'h':
            print_help(stdout, argv[0]);
            return 0;
        case '?':
            fprintf(stderr, "Unknown or incomplete option: %s (see --help)\n", argv[optind - 1]);
            return 1;
        }
    }
    if (!*device) {
        fprintf(stderr, "Missing --device /dev/videoN.\n\n");
        print_help(stderr, argv[0]);
        return 1;
    }
    if (optind != argc || !*directory || width < 1 || height < 1 ||
        width > 8192 || height > 8192 || (width & 1) || (height & 1) ||
        frames < 1 || frames > 60 || timeout_ms < 1 || timeout_ms > 15000) {
        fprintf(stderr, "Invalid arguments: use even dimensions and valid limits (see --help)\n");
        return 1;
    }
    struct sigaction action = { .sa_handler = cancel_capture };
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGINT, &action, NULL) < 0 || sigaction(SIGTERM, &action, NULL) < 0) {
        perror("sigaction"); return 1;
    }
    int fd = open(device, O_RDWR | O_NONBLOCK);
    if (fd < 0) { perror(device); return 1; }
    int result = 1, streaming = 0, buffers_requested = 0;
    struct mapped_buffer *mappings = NULL;
    struct v4l2_requestbuffers request = {0};
    struct v4l2_capability capabilities;
    enum v4l2_buf_type type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    if (xioctl(fd, VIDIOC_QUERYCAP, &capabilities) < 0) {
        perror("VIDIOC_QUERYCAP"); goto cleanup;
    }
    uint32_t caps = capabilities.capabilities & V4L2_CAP_DEVICE_CAPS
                        ? capabilities.device_caps : capabilities.capabilities;
    if (!(caps & V4L2_CAP_STREAMING)) {
        fprintf(stderr, "Device does not support streaming\n"); goto cleanup;
    }
    if (caps & V4L2_CAP_VIDEO_CAPTURE_MPLANE)
        type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;
    else if (!(caps & V4L2_CAP_VIDEO_CAPTURE)) {
        fprintf(stderr, "Device is not a capture node\n"); goto cleanup;
    }
    struct v4l2_format format = { .type = type };
    if (type == V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE) {
        format.fmt.pix_mp.width = width; format.fmt.pix_mp.height = height;
        format.fmt.pix_mp.pixelformat = requested_format;
        format.fmt.pix_mp.field = V4L2_FIELD_NONE;
    } else {
        format.fmt.pix.width = width; format.fmt.pix.height = height;
        format.fmt.pix.pixelformat = requested_format;
        format.fmt.pix.field = V4L2_FIELD_NONE;
    }
    if (xioctl(fd, VIDIOC_S_FMT, &format) < 0) {
        perror("VIDIOC_S_FMT"); goto cleanup;
    }
    unsigned plane_count = 1, strides[VIDEO_MAX_PLANES] = {0};
    uint32_t fourcc, colorspace, encoding, quantization;
    if (type == V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE) {
        width = format.fmt.pix_mp.width; height = format.fmt.pix_mp.height;
        fourcc = format.fmt.pix_mp.pixelformat;
        colorspace = format.fmt.pix_mp.colorspace;
        encoding = format.fmt.pix_mp.ycbcr_enc;
        quantization = format.fmt.pix_mp.quantization;
        plane_count = format.fmt.pix_mp.num_planes;
        if (plane_count < 1 || plane_count > VIDEO_MAX_PLANES) goto cleanup;
        for (unsigned plane = 0; plane < plane_count; ++plane)
            strides[plane] = format.fmt.pix_mp.plane_fmt[plane].bytesperline;
    } else {
        width = format.fmt.pix.width; height = format.fmt.pix.height;
        fourcc = format.fmt.pix.pixelformat; strides[0] = format.fmt.pix.bytesperline;
        colorspace = format.fmt.pix.colorspace;
        encoding = format.fmt.pix.ycbcr_enc;
        quantization = format.fmt.pix.quantization;
    }
    if (width < 1 || height < 1 || width > 8192 || height > 8192 ||
        (width & 1) || (height & 1) ||
        !((fourcc == V4L2_PIX_FMT_NV12 && plane_count == 1) ||
          (fourcc == V4L2_PIX_FMT_NV12M && plane_count == 2))) {
        fprintf(stderr, "Negotiated layout is not supported NV12/NV12M\n"); goto cleanup;
    }
    if (colorspace == V4L2_COLORSPACE_DEFAULT)
        colorspace = V4L2_MAP_COLORSPACE_DEFAULT(width <= 720 && height <= 576,
                                                 width <= 1920 && height <= 1080);
    if (encoding == V4L2_YCBCR_ENC_DEFAULT)
        encoding = V4L2_MAP_YCBCR_ENC_DEFAULT(colorspace);
    if (quantization == V4L2_QUANTIZATION_DEFAULT)
        quantization = V4L2_MAP_QUANTIZATION_DEFAULT(0, colorspace, encoding);
    printf("format: %dx%d fourcc=%c%c%c%c planes=%u stride_y=%u\n", width, height,
           fourcc & 255, (fourcc >> 8) & 255, (fourcc >> 16) & 255,
           (fourcc >> 24) & 255, plane_count, strides[0]);
    request.count = 4; request.type = type; request.memory = V4L2_MEMORY_MMAP;
    if (xioctl(fd, VIDIOC_REQBUFS, &request) < 0) {
        perror("VIDIOC_REQBUFS"); goto cleanup;
    }
    buffers_requested = 1;
    if (!request.count || request.count > 64) goto cleanup;
    mappings = calloc(request.count, sizeof(*mappings));
    if (!mappings) goto cleanup;
    for (unsigned index = 0; index < request.count; ++index) {
        struct v4l2_plane planes[VIDEO_MAX_PLANES] = {0};
        struct v4l2_buffer buffer = { .type = type, .memory = V4L2_MEMORY_MMAP,
                                      .index = index };
        if (type == V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE) {
            buffer.m.planes = planes; buffer.length = plane_count;
        }
        if (xioctl(fd, VIDIOC_QUERYBUF, &buffer) < 0) {
            perror("VIDIOC_QUERYBUF"); goto cleanup;
        }
        if (type == V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE && buffer.length != plane_count)
            goto cleanup;
        for (unsigned plane = 0; plane < plane_count; ++plane) {
            size_t length = type == V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE
                                ? planes[plane].length : buffer.length;
            off_t offset = type == V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE
                               ? planes[plane].m.mem_offset : buffer.m.offset;
            void *data = mmap(NULL, length, PROT_READ | PROT_WRITE, MAP_SHARED, fd, offset);
            if (data == MAP_FAILED) { perror("mmap"); goto cleanup; }
            mappings[index].planes[plane].data = data;
            mappings[index].planes[plane].length = length;
        }
        if (xioctl(fd, VIDIOC_QBUF, &buffer) < 0) {
            perror("VIDIOC_QBUF"); goto cleanup;
        }
    }
    if (xioctl(fd, VIDIOC_STREAMON, &type) < 0) {
        perror("VIDIOC_STREAMON"); goto cleanup;
    }
    streaming = 1;
    for (int frame_number = 0; frame_number < frames; ++frame_number) {
        if (wait_frame(fd, timeout_ms) < 0) { perror("wait frame"); goto cleanup; }
        struct v4l2_plane planes[VIDEO_MAX_PLANES] = {0};
        struct v4l2_buffer buffer = { .type = type, .memory = V4L2_MEMORY_MMAP };
        if (type == V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE) {
            buffer.m.planes = planes; buffer.length = plane_count;
        }
        if (xioctl(fd, VIDIOC_DQBUF, &buffer) < 0) {
            perror("VIDIOC_DQBUF"); goto cleanup;
        }
        if (buffer.index >= request.count || (buffer.flags & V4L2_BUF_FLAG_ERROR) ||
            (type == V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE && buffer.length != plane_count)) {
            fprintf(stderr, "Invalid or damaged frame\n"); goto cleanup;
        }
        if (cancelled) goto cleanup;
        if (save_frame(directory, (unsigned)frame_number, (unsigned)width,
                       (unsigned)height, fourcc, raw_output, encoding, quantization, strides, plane_count,
                       &mappings[buffer.index], &buffer, planes) < 0) {
            perror("save frame"); goto cleanup;
        }
        if (xioctl(fd, VIDIOC_QBUF, &buffer) < 0) {
            perror("VIDIOC_QBUF"); goto cleanup;
        }
    }
    result = 0;
cleanup:
    if (streaming && xioctl(fd, VIDIOC_STREAMOFF, &type) < 0) {
        perror("VIDIOC_STREAMOFF"); result = 1;
    }
    if (mappings) {
        for (unsigned index = 0; index < request.count; ++index)
            for (unsigned plane = 0; plane < VIDEO_MAX_PLANES; ++plane)
                if (mappings[index].planes[plane].data &&
                    munmap(mappings[index].planes[plane].data,
                           mappings[index].planes[plane].length) < 0) result = 1;
        free(mappings);
    }
    if (buffers_requested) {
        request.count = 0;
        if (xioctl(fd, VIDIOC_REQBUFS, &request) < 0) result = 1;
    }
    if (close(fd) < 0) result = 1;
    if (cancelled) return 130;
    if (!result) printf("Done: captured=%d\n", frames);
    return result;
}
