#include "cenaria_video.h"

#import <AVFoundation/AVFoundation.h>
#import <CoreVideo/CoreVideo.h>
#import <Photos/Photos.h>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

using namespace godot;

@interface CenariaVideoWriter : NSObject
@property(nonatomic, strong) AVAssetWriter *writer;
@property(nonatomic, strong) AVAssetWriterInput *input;
@property(nonatomic, strong) AVAssetWriterInputPixelBufferAdaptor *adaptor;
@property(nonatomic) int width;
@property(nonatomic) int height;
@property(nonatomic) int fps;
@end

@implementation CenariaVideoWriter
@end

static NSString *to_ns(const String &s) {
	return [NSString stringWithUTF8String:s.utf8().get_data()];
}

static String from_ns(NSString *s) {
	return String::utf8(s ? s.UTF8String : "");
}

static CenariaVideoWriter *W(void *p) {
	return (__bridge CenariaVideoWriter *)p;
}

void CenariaVideo::_bind_methods() {
	ClassDB::bind_method(D_METHOD("begin", "path", "width", "height", "fps", "bitrate"), &CenariaVideo::begin);
	ClassDB::bind_method(D_METHOD("add_frame", "rgba", "index"), &CenariaVideo::add_frame);
	ClassDB::bind_method(D_METHOD("finish"), &CenariaVideo::finish);
	ClassDB::bind_method(D_METHOD("save_to_gallery", "path"), &CenariaVideo::save_to_gallery);
	ADD_SIGNAL(MethodInfo("gallery_saved", PropertyInfo(Variant::STRING, "error")));
}

CenariaVideo::~CenariaVideo() {
	if (impl) {
		CFBridgingRelease(impl);
		impl = nullptr;
	}
}

String CenariaVideo::begin(const String &p_path, int p_width, int p_height, int p_fps, int p_bitrate) {
	if (impl) {
		return "já existe uma gravação em andamento";
	}
	if (p_width % 2 || p_height % 2) {
		return "largura e altura precisam ser pares";
	}
	NSURL *url = [NSURL fileURLWithPath:to_ns(p_path)];
	[[NSFileManager defaultManager] removeItemAtURL:url error:nil];
	[[NSFileManager defaultManager] createDirectoryAtURL:[url URLByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];

	NSError *err = nil;
	AVAssetWriter *writer = [[AVAssetWriter alloc] initWithURL:url fileType:AVFileTypeMPEG4 error:&err];
	if (!writer) {
		return "AVAssetWriter: " + from_ns(err.localizedDescription);
	}
	NSDictionary *settings = @{
		AVVideoCodecKey : AVVideoCodecTypeH264,
		AVVideoWidthKey : @(p_width),
		AVVideoHeightKey : @(p_height),
		AVVideoCompressionPropertiesKey : @{
			AVVideoAverageBitRateKey : @(p_bitrate),
			AVVideoExpectedSourceFrameRateKey : @(p_fps),
			AVVideoMaxKeyFrameIntervalKey : @(p_fps),
		},
	};
	AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:settings];
	input.expectsMediaDataInRealTime = NO;
	NSDictionary *attrs = @{
		(id)kCVPixelBufferPixelFormatTypeKey : @(kCVPixelFormatType_32BGRA),
		(id)kCVPixelBufferWidthKey : @(p_width),
		(id)kCVPixelBufferHeightKey : @(p_height),
	};
	AVAssetWriterInputPixelBufferAdaptor *adaptor = [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input sourcePixelBufferAttributes:attrs];
	if (![writer canAddInput:input]) {
		return "AVAssetWriter não aceitou a entrada de vídeo";
	}
	[writer addInput:input];
	if (![writer startWriting]) {
		return "startWriting: " + from_ns(writer.error.localizedDescription);
	}
	[writer startSessionAtSourceTime:kCMTimeZero];

	CenariaVideoWriter *w = [CenariaVideoWriter new];
	w.writer = writer;
	w.input = input;
	w.adaptor = adaptor;
	w.width = p_width;
	w.height = p_height;
	w.fps = p_fps;
	impl = (void *)CFBridgingRetain(w);
	return "";
}

String CenariaVideo::add_frame(const PackedByteArray &p_rgba, int p_index) {
	if (!impl) {
		return "gravação não iniciada";
	}
	CenariaVideoWriter *w = W(impl);
	const int64_t expected = (int64_t)w.width * w.height * 4;
	if (p_rgba.size() < expected) {
		return "quadro menor que o esperado";
	}
	// sem tempo real: espera o codificador liberar espaço (até ~5 s)
	for (int i = 0; i < 500 && !w.input.readyForMoreMediaData; i++) {
		[NSThread sleepForTimeInterval:0.01];
	}
	if (!w.input.readyForMoreMediaData) {
		return "codificador não ficou pronto";
	}
	CVPixelBufferRef pb = NULL;
	if (CVPixelBufferPoolCreatePixelBuffer(NULL, w.adaptor.pixelBufferPool, &pb) != kCVReturnSuccess || !pb) {
		return "não consegui criar o pixel buffer";
	}
	CVPixelBufferLockBaseAddress(pb, 0);
	uint8_t *dst = (uint8_t *)CVPixelBufferGetBaseAddress(pb);
	const size_t stride = CVPixelBufferGetBytesPerRow(pb);
	const uint8_t *src = p_rgba.ptr();
	for (int y = 0; y < w.height; y++) {
		const uint8_t *s = src + (size_t)y * w.width * 4;
		uint8_t *d = dst + (size_t)y * stride;
		for (int x = 0; x < w.width; x++) {
			d[0] = s[2]; // B
			d[1] = s[1]; // G
			d[2] = s[0]; // R
			d[3] = 255;
			s += 4;
			d += 4;
		}
	}
	CVPixelBufferUnlockBaseAddress(pb, 0);
	BOOL ok = [w.adaptor appendPixelBuffer:pb withPresentationTime:CMTimeMake(p_index, w.fps)];
	CVPixelBufferRelease(pb);
	if (!ok) {
		return "appendPixelBuffer: " + from_ns(w.writer.error.localizedDescription);
	}
	return "";
}

String CenariaVideo::finish() {
	if (!impl) {
		return "gravação não iniciada";
	}
	CenariaVideoWriter *w = (CenariaVideoWriter *)CFBridgingRelease(impl);
	impl = nullptr;
	[w.input markAsFinished];
	dispatch_semaphore_t done = dispatch_semaphore_create(0);
	[w.writer finishWritingWithCompletionHandler:^{
		dispatch_semaphore_signal(done);
	}];
	dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC));
	if (w.writer.status != AVAssetWriterStatusCompleted) {
		return "finishWriting: " + from_ns(w.writer.error.localizedDescription);
	}
	return "";
}

String CenariaVideo::save_to_gallery(const String &p_path) {
	NSURL *url = [NSURL fileURLWithPath:to_ns(p_path)];
	if (![[NSFileManager defaultManager] fileExistsAtPath:url.path]) {
		return "arquivo não encontrado";
	}
	ObjectID self_id = get_instance_id();
	void (^report)(String) = ^(String error) {
		Object *obj = ObjectDB::get_instance(self_id);
		if (obj) {
			obj->call_deferred("emit_signal", "gallery_saved", error);
		}
	};
	[PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly
											   handler:^(PHAuthorizationStatus status) {
												   if (status != PHAuthorizationStatusAuthorized && status != PHAuthorizationStatusLimited) {
													   report("sem permissão para salvar na galeria");
													   return;
												   }
												   [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
													   [PHAssetChangeRequest creationRequestForAssetFromVideoAtFileURL:url];
												   }
													   completionHandler:^(BOOL success, NSError *error) {
														   report(success ? String("") : from_ns(error.localizedDescription));
													   }];
											   }];
	return "pending";
}
