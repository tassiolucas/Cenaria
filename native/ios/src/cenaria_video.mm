#include "cenaria_video.h"

#import <AVFoundation/AVFoundation.h>
#import <CoreVideo/CoreVideo.h>
#import <Photos/Photos.h>
#import <Security/Security.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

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

@interface CenariaPickerDelegate : NSObject <UIDocumentPickerDelegate>
@property(nonatomic) CenariaVideo *owner;
@property(nonatomic) BOOL exporting;
@end

@implementation CenariaPickerDelegate
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
	if (self.exporting) {
		self.owner->call_deferred("emit_signal", "file_exported", urls.count > 0);
	} else {
		self.owner->call_deferred("emit_signal", "file_picked", from_ns(urls.firstObject.path));
	}
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
	if (self.exporting) {
		self.owner->call_deferred("emit_signal", "file_exported", false);
	} else {
		self.owner->call_deferred("emit_signal", "file_picked", String());
	}
}
@end

// o seletor só guarda uma referência fraca para o delegate
static CenariaPickerDelegate *picker_delegate = nil;

static void present_picker(UIDocumentPickerViewController *picker, CenariaVideo *owner, BOOL exporting) {
	picker_delegate = [[CenariaPickerDelegate alloc] init];
	picker_delegate.owner = owner;
	picker_delegate.exporting = exporting;
	picker.delegate = picker_delegate;
	UIWindow *window = nil;
	for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
		if ([scene isKindOfClass:UIWindowScene.class]) {
			for (UIWindow *w in ((UIWindowScene *)scene).windows) {
				if (!window || w.isKeyWindow) {
					window = w;
				}
			}
		}
	}
	if (!window) {
		window = UIApplication.sharedApplication.delegate.window;
	}
	UIViewController *top = window.rootViewController;
	while (top.presentedViewController) {
		top = top.presentedViewController;
	}
	[top presentViewController:picker animated:YES completion:nil];
}

void CenariaVideo::pick_file() {
	dispatch_async(dispatch_get_main_queue(), ^{
		// .cenaria não é um tipo registrado: aceita qualquer arquivo e o app confere o conteúdo
		UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[ UTTypeItem ] asCopy:YES];
		present_picker(picker, this, NO);
	});
}

void CenariaVideo::export_file(const String &p_path) {
	NSURL *url = [NSURL fileURLWithPath:to_ns(p_path)];
	dispatch_async(dispatch_get_main_queue(), ^{
		UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForExportingURLs:@[ url ] asCopy:YES];
		present_picker(picker, this, YES);
	});
}

void CenariaVideo::extract_frames(const String &p_path, const String &p_dir, int p_fps, int p_max_edge) {
	NSString *path = to_ns(p_path);
	NSString *dir = to_ns(p_dir);
	const int fps = p_fps > 0 ? p_fps : 12;
	const int edge = p_max_edge > 0 ? p_max_edge : 960;
	const uint64_t self_id = get_instance_id();
	dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
		void (^done)(String) = ^(String error) {
			Object *obj = ObjectDB::get_instance(self_id);
			if (obj) {
				obj->call_deferred("emit_signal", "frames_done", error);
			}
		};
		[[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
		AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
		const double seconds = CMTimeGetSeconds(asset.duration);
		if (!(seconds > 0) || [asset tracksWithMediaType:AVMediaTypeVideo].count == 0) {
			done("o aparelho não consegue ler este vídeo");
			return;
		}
		AVAssetImageGenerator *gen = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
		gen.appliesPreferredTrackTransform = YES;
		gen.maximumSize = CGSizeMake(edge, edge);
		gen.requestedTimeToleranceBefore = kCMTimeZero;
		gen.requestedTimeToleranceAfter = kCMTimeZero;
		const int total = MAX((int)floor(seconds * fps + 0.001), 1);
		for (int i = 0; i < total; i++) {
			@autoreleasepool {
				NSError *err = nil;
				CGImageRef image = [gen copyCGImageAtTime:CMTimeMake(i, fps) actualTime:NULL error:&err];
				if (!image) {
					done("quadro " + String::num_int64(i) + ": " + from_ns(err.localizedDescription));
					return;
				}
				NSData *jpg = UIImageJPEGRepresentation([UIImage imageWithCGImage:image], 0.85);
				CGImageRelease(image);
				if (![jpg writeToFile:[dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%05d.jpg", i]] atomically:NO]) {
					done("não consegui gravar os quadros (espaço no aparelho?)");
					return;
				}
			}
			if (i % 6 == 0) {
				Object *obj = ObjectDB::get_instance(self_id);
				if (obj) {
					obj->call_deferred("emit_signal", "frames_progress", i + 1, total);
				}
			}
		}
		done("");
	});
}

void CenariaVideo::_bind_methods() {
	ClassDB::bind_method(D_METHOD("begin", "path", "width", "height", "fps", "bitrate"), &CenariaVideo::begin);
	ClassDB::bind_method(D_METHOD("add_frame", "rgba", "index"), &CenariaVideo::add_frame);
	ClassDB::bind_method(D_METHOD("finish"), &CenariaVideo::finish);
	ClassDB::bind_method(D_METHOD("save_to_gallery", "path"), &CenariaVideo::save_to_gallery);
	ClassDB::bind_method(D_METHOD("secret_set", "name", "value"), &CenariaVideo::secret_set);
	ClassDB::bind_method(D_METHOD("secret_get", "name"), &CenariaVideo::secret_get);
	ADD_SIGNAL(MethodInfo("gallery_saved", PropertyInfo(Variant::STRING, "error")));
	ClassDB::bind_method(D_METHOD("pick_file"), &CenariaVideo::pick_file);
	ClassDB::bind_method(D_METHOD("export_file", "path"), &CenariaVideo::export_file);
	ADD_SIGNAL(MethodInfo("file_picked", PropertyInfo(Variant::STRING, "path")));
	ADD_SIGNAL(MethodInfo("file_exported", PropertyInfo(Variant::BOOL, "ok")));
	ClassDB::bind_method(D_METHOD("extract_frames", "path", "dir", "fps", "max_edge"), &CenariaVideo::extract_frames);
	ADD_SIGNAL(MethodInfo("frames_progress", PropertyInfo(Variant::INT, "done"), PropertyInfo(Variant::INT, "total")));
	ADD_SIGNAL(MethodInfo("frames_done", PropertyInfo(Variant::STRING, "error")));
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
	uint64_t self_id = get_instance_id();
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

static NSMutableDictionary *secret_query(const String &p_name) {
	NSMutableDictionary *q = [NSMutableDictionary dictionary];
	q[(__bridge id)kSecClass] = (__bridge id)kSecClassGenericPassword;
	q[(__bridge id)kSecAttrService] = @"app.cenaria.segredos";
	q[(__bridge id)kSecAttrAccount] = to_ns(p_name);
	return q;
}

String CenariaVideo::secret_set(const String &p_name, const String &p_value) {
	NSMutableDictionary *q = secret_query(p_name);
	OSStatus st = SecItemDelete((__bridge CFDictionaryRef)q);
	if (st != errSecSuccess && st != errSecItemNotFound) {
		return "Keychain: " + String::num_int64(st);
	}
	if (p_value.is_empty()) {
		return "";
	}
	q[(__bridge id)kSecValueData] = [to_ns(p_value) dataUsingEncoding:NSUTF8StringEncoding];
	// só com o aparelho desbloqueado, e sem ir para backup nem para outro aparelho
	q[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly;
	st = SecItemAdd((__bridge CFDictionaryRef)q, NULL);
	return st == errSecSuccess ? String("") : "Keychain: " + String::num_int64(st);
}

String CenariaVideo::secret_get(const String &p_name) {
	NSMutableDictionary *q = secret_query(p_name);
	q[(__bridge id)kSecReturnData] = @YES;
	q[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
	CFTypeRef found = NULL;
	if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &found) != errSecSuccess || found == NULL) {
		return "";
	}
	NSData *data = CFBridgingRelease(found);
	return from_ns([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]);
}
