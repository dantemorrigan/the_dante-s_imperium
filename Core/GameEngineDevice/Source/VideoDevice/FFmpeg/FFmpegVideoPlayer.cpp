/*
**	Command & Conquer Generals Zero Hour(tm)
**	Copyright 2025 TheSuperHackers
**
**	This program is free software: you can redistribute it and/or modify
**	it under the terms of the GNU General Public License as published by
**	the Free Software Foundation, either version 3 of the License, or
**	(at your option) any later version.
**
**	This program is distributed in the hope that it will be useful,
**	but WITHOUT ANY WARRANTY; without even the implied warranty of
**	MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
**	GNU General Public License for more details.
**
**	You should have received a copy of the GNU General Public License
**	along with this program.  If not, see <http://www.gnu.org/licenses/>.
*/

////////////////////////////////////////////////////////////////////////////////
//																																						//
//  (c) 2001-2003 Electronic Arts Inc.																				//
//																																						//
////////////////////////////////////////////////////////////////////////////////

//////// FFmpegVideoPlayer.cpp ///////////////////////////
// Stephan Vedder, April 2025
/////////////////////////////////////////////////

//----------------------------------------------------------------------------
//         Includes
//----------------------------------------------------------------------------

#include "Lib/BaseType.h"
#include "VideoDevice/FFmpeg/FFmpegVideoPlayer.h"
#include "Common/AudioAffect.h"
#include "Common/GameAudio.h"
#include "Common/GameMemory.h"
#include "Common/GlobalData.h"
#include "Common/Registry.h"
#include "Common/FileSystem.h"
#if RTS_ZEROHOUR
#include "Common/ImperiumLanguagePack.h"
#endif

#include "VideoDevice/FFmpeg/FFmpegFile.h"

extern "C" {
	#include <libavcodec/avcodec.h>
	#include <libavutil/imgutils.h>
	#include <libswscale/swscale.h>
}

// GeneralsX @build Mr. Meeseeks 17/06/2026 Prioritize MiniAudio backend over OpenAL to prevent redefinition conflicts
#ifdef SAGE_USE_MINIAUDIO
#include "MiniAudioDevice/MiniAudioManager.h"
#include "MiniAudioDevice/MiniAudioStream.h"
#elif defined(SAGE_USE_OPENAL)
#include "OpenALAudioDevice/OpenALAudioManager.h"
#include "OpenALAudioDevice/OpenALAudioStream.h"
#endif

#include <chrono>
#include <cstring>
#include <limits>

#if defined(__ANDROID__)
#include <android/log.h>
#endif

//----------------------------------------------------------------------------
//         Externals
//----------------------------------------------------------------------------



//----------------------------------------------------------------------------
//         Defines
//----------------------------------------------------------------------------
#define VIDEO_LANG_PATH_FORMAT "Data/%s/Movies/%s.%s"
#define VIDEO_PATH	"Data\\Movies"
#define VIDEO_EXT		"bik"



//----------------------------------------------------------------------------
//         Private Types
//----------------------------------------------------------------------------



//----------------------------------------------------------------------------
//         Private Data
//----------------------------------------------------------------------------



//----------------------------------------------------------------------------
//         Public Data
//----------------------------------------------------------------------------



//----------------------------------------------------------------------------
//         Private Prototypes
//----------------------------------------------------------------------------



//----------------------------------------------------------------------------
//         Private Functions
//----------------------------------------------------------------------------



//----------------------------------------------------------------------------
//         Public Functions
//----------------------------------------------------------------------------


//============================================================================
// FFmpegVideoPlayer::FFmpegVideoPlayer
//============================================================================

FFmpegVideoPlayer::FFmpegVideoPlayer()
{

}

//============================================================================
// FFmpegVideoPlayer::~FFmpegVideoPlayer
//============================================================================

FFmpegVideoPlayer::~FFmpegVideoPlayer()
{
	deinit();
}

//============================================================================
// FFmpegVideoPlayer::init
//============================================================================

void	FFmpegVideoPlayer::init()
{
	// Need to load the stuff from the ini file.
	VideoPlayer::init();

	initializeBinkWithMiles();
}

//============================================================================
// FFmpegVideoPlayer::deinit
//============================================================================

void FFmpegVideoPlayer::deinit()
{
	TheAudio->releaseHandleForBink();
	VideoPlayer::deinit();
}

//============================================================================
// FFmpegVideoPlayer::reset
//============================================================================

void	FFmpegVideoPlayer::reset()
{
	VideoPlayer::reset();
}

//============================================================================
// FFmpegVideoPlayer::update
//============================================================================

void	FFmpegVideoPlayer::update()
{
	VideoPlayer::update();

}

//============================================================================
// FFmpegVideoPlayer::loseFocus
//============================================================================

void	FFmpegVideoPlayer::loseFocus()
{
	VideoPlayer::loseFocus();
}

//============================================================================
// FFmpegVideoPlayer::regainFocus
//============================================================================

void	FFmpegVideoPlayer::regainFocus()
{
	VideoPlayer::regainFocus();
}

//============================================================================
// FFmpegVideoPlayer::createStream
//============================================================================

VideoStreamInterface* FFmpegVideoPlayer::createStream( File* file )
{

	if ( file == nullptr )
	{
		return nullptr;
	}

	FFmpegFile* ffmpegHandle = NEW FFmpegFile();
	if(!ffmpegHandle->open(file))
	{
		delete ffmpegHandle;
		return nullptr;
	}

	FFmpegVideoStream* stream = NEW FFmpegVideoStream(ffmpegHandle);
	if (!stream->m_frame)
	{
		delete stream;
		return nullptr;
	}

	stream->m_next = m_firstStream;
	stream->m_player = this;
	m_firstStream = stream;

	return stream;
}

//============================================================================
// FFmpegVideoPlayer::open
//============================================================================

static void logStartupMovie(AsciiString title, const char* status)
{
#if defined(__ANDROID__)
	__android_log_print(ANDROID_LOG_INFO, "ImperiumStartup", "%s: %s", title.str(), status);
#else
	fprintf(stderr, "[ImperiumStartup] %s: %s\n", title.str(), status);
#endif
}

VideoStreamInterface*	FFmpegVideoPlayer::open( AsciiString movieTitle )
{
	const bool startupMovie = movieTitle.compareNoCase("EALogoMovie") == 0
		|| movieTitle.compareNoCase("EALogoMovie640") == 0
		|| movieTitle.compareNoCase("Sizzle") == 0
		|| movieTitle.compareNoCase("Sizzle640") == 0;
	const Video* video = getVideo(movieTitle);
	if (!video)
	{
		if (startupMovie)
			logStartupMovie(movieTitle, "missing video definition");
		return nullptr;
	}

	if (TheGlobalData->m_modDir.isNotEmpty())
	{
		// GeneralsX @bugfix Antigravity 10/12/2026 Use platform-safe forward slash in mod video path.
		char path[_MAX_PATH];
		snprintf(path, ARRAY_SIZE(path), "%s%s/%s.%s", TheGlobalData->m_modDir.str(), VIDEO_PATH, video->m_filename.str(), VIDEO_EXT);
		if (File* file = TheFileSystem->openFile(path))
			return createStream(file);
	}

	const AsciiString language = GetRegistryLanguage();
	char localizedPath[_MAX_PATH];
	char defaultPath[_MAX_PATH];
	snprintf(localizedPath, ARRAY_SIZE(localizedPath), VIDEO_LANG_PATH_FORMAT, language.str(), video->m_filename.str(), VIDEO_EXT);
	snprintf(defaultPath, ARRAY_SIZE(defaultPath), "%s\\%s.%s", VIDEO_PATH, video->m_filename.str(), VIDEO_EXT);
	File* file = nullptr;
#if RTS_ZEROHOUR
	// GeneralsX @feature Gemini 09/12/2026 Prefer localized Bink movies from the mounted Imperium language pack before loose English files.
	if (ImperiumLanguagePack::isMounted())
	{
		char overlayPath[_MAX_PATH];
		snprintf(overlayPath, ARRAY_SIZE(overlayPath), "%s%s.%s",
			ImperiumLanguagePack::movieLookupPrefix, video->m_filename.str(), VIDEO_EXT);
		file = TheFileSystem->openFile(overlayPath);
	}
#endif
	if (!file)
		file = TheFileSystem->openFile(localizedPath);
	if (!file)
		file = TheFileSystem->openFile(defaultPath);

	// Some original installations have the startup movies renamed with a .bak suffix.
	// Keep them readable without editing the installation or changing campaign lookups.

	if (!file && startupMovie)
	{
		char backupPath[_MAX_PATH + sizeof(".bak")];
		snprintf(backupPath, ARRAY_SIZE(backupPath), "%s.bak", localizedPath);
		file = TheFileSystem->openFile(backupPath);
		if (!file)
		{
			snprintf(backupPath, ARRAY_SIZE(backupPath), "%s.bak", defaultPath);
			file = TheFileSystem->openFile(backupPath);
		}
	}

	if (!file)
	{
		if (startupMovie)
			logStartupMovie(movieTitle, "movie file missing");
		return nullptr;
	}

	VideoStreamInterface* stream = createStream(file);
	if (startupMovie)
		logStartupMovie(movieTitle, stream ? "first frame decoded" : "could not decode first frame");
	return stream;
}

//============================================================================
// FFmpegVideoPlayer::load
//============================================================================

VideoStreamInterface*	FFmpegVideoPlayer::load( AsciiString movieTitle )
{
	return open(movieTitle); // load() used to have the same body as open(), so I'm combining them.  Munkee.
}

//============================================================================
//============================================================================
void FFmpegVideoPlayer::notifyVideoPlayerOfNewProvider( Bool nowHasValid )
{
	if (!nowHasValid) {
		TheAudio->releaseHandleForBink();
		//BinkSetSoundTrack(0, 0);
	} else {
		initializeBinkWithMiles();
	}
}

//============================================================================
//============================================================================
void FFmpegVideoPlayer::initializeBinkWithMiles()
{
	Int retVal = 0;
	void *driver = TheAudio->getHandleForBink();

	if ( driver )
	{
		//retVal = BinkSoundUseDirectSound(driver);
	}
	if( !driver || retVal == 0)
	{
		//BinkSetSoundTrack ( 0,0 );
	}
}

//============================================================================
// FFmpegVideoStream::FFmpegVideoStream
//============================================================================

FFmpegVideoStream::FFmpegVideoStream(FFmpegFile* file)
: m_ffmpegFile(file)
{
	m_ffmpegFile->setFrameCallback(onFrame);
	m_ffmpegFile->setUserData(this);

	// GeneralsX @build Mr. Meeseeks 17/06/2026 Prioritize MiniAudio backend over OpenAL to prevent redefinition conflicts
#ifdef SAGE_USE_MINIAUDIO
	MiniAudioStream* audioStream = (MiniAudioStream*)TheAudio->getHandleForBink();
	if (audioStream)
		audioStream->reset();
#elif defined(SAGE_USE_OPENAL)
	// Release the audio handle if it's already in use
	OpenALAudioStream* audioStream = (OpenALAudioStream*)TheAudio->getHandleForBink();
	if (audioStream)
		audioStream->reset();
#endif

	// Decode until we have our first video frame
	while (m_good && m_gotFrame == false)
		m_good = m_ffmpegFile->decodePacket();

#if defined(SAGE_USE_MINIAUDIO) || defined(SAGE_USE_OPENAL)
	if (audioStream)
	{
		audioStream->setVolume(1.0f);
		audioStream->play();
	}
#endif

	m_startTime = std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::system_clock::now().time_since_epoch()).count();
}

//============================================================================
// FFmpegVideoStream::~FFmpegVideoStream
//============================================================================

FFmpegVideoStream::~FFmpegVideoStream()
{
	// GeneralsX @bugfix fbraz3 20/04/2026 Stop and clear queued OpenAL buffers so video audio
	// does not bleed into gameplay after the loading screen closes the stream.
	// Issue: https://github.com/fbraz3/GeneralsX/issues/38
#ifdef SAGE_USE_MINIAUDIO
	if (TheAudio)
	{
		MiniAudioStream* audioStream = (MiniAudioStream*)TheAudio->getHandleForBink();
		if (audioStream)
			audioStream->reset();
	}
#elif defined(SAGE_USE_OPENAL)
	if (TheAudio)
	{
		OpenALAudioStream* audioStream = (OpenALAudioStream*)TheAudio->getHandleForBink();
		if (audioStream)
			audioStream->reset();
	}
#endif
	av_freep(&m_audioBuffer);
	av_frame_free(&m_frame);
	av_frame_free(&m_scaledFrame);
	sws_freeContext(m_swsContext);
	delete m_ffmpegFile;
}

void FFmpegVideoStream::onFrame(AVFrame *frame, int stream_idx, int stream_type, void *user_data)
{
	FFmpegVideoStream *videoStream = static_cast<FFmpegVideoStream *>(user_data);
	if (stream_type == AVMEDIA_TYPE_VIDEO) {
		av_frame_free(&videoStream->m_frame);
		videoStream->m_frame = av_frame_clone(frame);
		videoStream->m_gotFrame = true;
	}
#if defined(SAGE_USE_OPENAL) || defined(SAGE_USE_MINIAUDIO)
	else if (stream_type == AVMEDIA_TYPE_AUDIO) {
#ifdef SAGE_USE_MINIAUDIO
		MiniAudioStream* audioStream = (MiniAudioStream*)TheAudio->getHandleForBink();
#elif defined(SAGE_USE_OPENAL)
		OpenALAudioStream* audioStream = (OpenALAudioStream*)TheAudio->getHandleForBink();
#endif
		if (!audioStream)
			return;

		AVSampleFormat sampleFmt = static_cast<AVSampleFormat>(frame->format);
		const int bytesPerSample = av_get_bytes_per_sample(sampleFmt);
		const int frameSize = av_samples_get_buffer_size(nullptr, frame->ch_layout.nb_channels, frame->nb_samples, sampleFmt, 1);
		if (frameSize <= 0 || bytesPerSample <= 0 || frame->ch_layout.nb_channels <= 0 || frame->nb_samples <= 0)
			return;

		int outputBitsPerSample = bytesPerSample * 8;
		int outputFrameSize = frameSize;
		uint8_t* frameData = frame->data[0];

		// GeneralsX @bugfix fbraz3 23/04/2026 Convert float32 FFmpeg output to PCM16 for robust OpenAL compatibility.
		// Issue: https://github.com/fbraz3/GeneralsX/issues/38
		if (sampleFmt == AV_SAMPLE_FMT_FLT || sampleFmt == AV_SAMPLE_FMT_FLTP)
		{
			outputBitsPerSample = 16;
			outputFrameSize = frame->nb_samples * frame->ch_layout.nb_channels * (int)sizeof(int16_t);
			videoStream->m_audioBuffer = static_cast<uint8_t*>(av_realloc(videoStream->m_audioBuffer, outputFrameSize));
			if (videoStream->m_audioBuffer == nullptr)
			{
				DEBUG_LOG(("Failed to allocate converted audio buffer"));
				return;
			}
			int16_t *dst = reinterpret_cast<int16_t *>(videoStream->m_audioBuffer);
			if (sampleFmt == AV_SAMPLE_FMT_FLTP)
			{
				for (int sample_idx = 0; sample_idx < frame->nb_samples; ++sample_idx)
				{
					for (int channel_idx = 0; channel_idx < frame->ch_layout.nb_channels; ++channel_idx)
					{
						const float sample = reinterpret_cast<const float *>(frame->data[channel_idx])[sample_idx];
						const float clamped = (sample < -1.0f) ? -1.0f : ((sample > 1.0f) ? 1.0f : sample);
						*dst++ = static_cast<int16_t>(clamped * 32767.0f);
					}
				}
			}
			else
			{
				const float *src = reinterpret_cast<const float *>(frame->data[0]);
				const int totalSamples = frame->nb_samples * frame->ch_layout.nb_channels;
				for (int i = 0; i < totalSamples; ++i)
				{
					const float clamped = (src[i] < -1.0f) ? -1.0f : ((src[i] > 1.0f) ? 1.0f : src[i]);
					*dst++ = static_cast<int16_t>(clamped * 32767.0f);
				}
			}
			frameData = videoStream->m_audioBuffer;
		}
		// The format is planar - convert it to interleaved
		else if (av_sample_fmt_is_planar(sampleFmt))
		{
			videoStream->m_audioBuffer = static_cast<uint8_t*>(av_realloc(videoStream->m_audioBuffer, outputFrameSize));
			if (videoStream->m_audioBuffer == nullptr)
			{
				DEBUG_LOG(("Failed to allocate audio buffer"));
				return;
			}
			// Write the samples into our audio buffer
			for (int sample_idx = 0; sample_idx < frame->nb_samples; sample_idx++)
			{
				int byte_offset = sample_idx * bytesPerSample;
				for (int channel_idx = 0; channel_idx < frame->ch_layout.nb_channels; channel_idx++)
				{
					uint8_t* dst = &videoStream->m_audioBuffer[byte_offset * frame->ch_layout.nb_channels + channel_idx * bytesPerSample];
					uint8_t* src = &frame->data[channel_idx][byte_offset];
					memcpy(dst, src, bytesPerSample);
				}
			}
			frameData = videoStream->m_audioBuffer;
		}

#ifdef SAGE_USE_MINIAUDIO
		ma_format format = ma_format_unknown;
		if (outputBitsPerSample == 8) format = ma_format_u8;
		else if (outputBitsPerSample == 16) format = ma_format_s16;
		else if (outputBitsPerSample == 32) format = ma_format_f32;
		audioStream->bufferData(frameData, outputFrameSize, format, frame->sample_rate, frame->ch_layout.nb_channels);
		audioStream->update();
#elif defined(SAGE_USE_OPENAL)
		ALenum format = OpenALAudioManager::getALFormat(frame->ch_layout.nb_channels, outputBitsPerSample);
		audioStream->bufferData(frameData, outputFrameSize, format, frame->sample_rate);
		audioStream->update();
#endif
	}
#endif
}


//============================================================================
// FFmpegVideoStream::update
//============================================================================

void FFmpegVideoStream::update()
{
#ifdef SAGE_USE_MINIAUDIO
	MiniAudioStream* audioStream = (MiniAudioStream*)TheAudio->getHandleForBink();
	if (audioStream) {
		if (!audioStream->isPlaying())
			audioStream->play();
		audioStream->update();
	}
#elif defined(SAGE_USE_OPENAL)
	// Resume audio playback only if not already playing.
	// Calling alSourcePlay() on an AL_PLAYING source restarts it from the
	// first unprocessed buffer (OpenAL 1.1 spec §4.3.9), which causes
	// effective silence when invoked every game frame.
	OpenALAudioStream* audioStream = (OpenALAudioStream*)TheAudio->getHandleForBink();
	if (audioStream && !audioStream->isPlaying()) {
		audioStream->play();
	}
#endif
	//BinkWait( m_handle );
}

//============================================================================
// FFmpegVideoStream::isFrameReady
//============================================================================

Bool FFmpegVideoStream::isFrameReady()
{
	uint64_t time = std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::system_clock::now().time_since_epoch()).count();
	bool ready = (time - m_startTime) >= m_ffmpegFile->getFrameTime() * frameIndex();
	return ready;

	//return !BinkWait( m_handle );
}

//============================================================================
// FFmpegVideoStream::frameDecompress
//============================================================================

void FFmpegVideoStream::frameDecompress()
{
	//BinkDoFrame( m_handle );
}

//============================================================================
// FFmpegVideoStream::frameRender
//============================================================================

void FFmpegVideoStream::frameRender(VideoBuffer* buffer)
{
	if (!buffer || !m_frame || !m_frame->data[0] || !buffer->width() || !buffer->height()
		|| buffer->width() > buffer->textureWidth() || buffer->height() > buffer->textureHeight())
		return;

	AVPixelFormat dst_pix_fmt;

	switch (buffer->format()) {
		case VideoBuffer::TYPE_R8G8B8:
			dst_pix_fmt = AV_PIX_FMT_RGB24;
			break;
		case VideoBuffer::TYPE_X8R8G8B8:
			dst_pix_fmt = AV_PIX_FMT_BGR0;
			break;
		case VideoBuffer::TYPE_A8R8G8B8:
			dst_pix_fmt = AV_PIX_FMT_BGRA;
			break;
		case VideoBuffer::TYPE_R5G6B5:
			dst_pix_fmt = AV_PIX_FMT_RGB565;
			break;
		case VideoBuffer::TYPE_X1R5G5B5:
			dst_pix_fmt = AV_PIX_FMT_RGB555;
			break;
		default:
			return;
	}

	const int targetWidth = static_cast<int>(buffer->width());
	const int targetHeight = static_cast<int>(buffer->height());
	const int rowBytes = av_image_get_linesize(dst_pix_fmt, targetWidth, 0);
	if (rowBytes <= 0 || targetHeight <= 0)
		return;

	if (!m_scaledFrame)
	{
		m_scaledFrame = av_frame_alloc();
		if (!m_scaledFrame)
			return;
	}
	if (!m_scaledFrame->data[0] || m_scaledFrame->width != targetWidth
		|| m_scaledFrame->height != targetHeight || m_scaledFrame->format != dst_pix_fmt)
	{
		av_frame_unref(m_scaledFrame);
		m_scaledFrame->width = targetWidth;
		m_scaledFrame->height = targetHeight;
		m_scaledFrame->format = dst_pix_fmt;
		if (av_frame_get_buffer(m_scaledFrame, 0) < 0)
			return;
	}

	// Let FFmpeg manage its plane arrays and SIMD padding. The graphics lock
	// only guarantees the visible pixels at the pitch returned by the driver.
	m_swsContext = sws_getCachedContext(m_swsContext,
		m_frame->width, m_frame->height, static_cast<AVPixelFormat>(m_frame->format),
		targetWidth, targetHeight, dst_pix_fmt, SWS_BICUBIC,
		nullptr, nullptr, nullptr);
	if (!m_swsContext || sws_scale(m_swsContext, m_frame->data, m_frame->linesize, 0, m_frame->height,
		m_scaledFrame->data, m_scaledFrame->linesize) != targetHeight)
		return;

	uint8_t* pixels = static_cast<uint8_t*>(buffer->lock());
	if (!pixels)
		return;

	const size_t pitch = buffer->pitch();
	if (pitch >= static_cast<size_t>(rowBytes) && pitch <= std::numeric_limits<Int>::max())
	{
		for (int y = 0; y < targetHeight; ++y)
		{
			std::memcpy(pixels + y * pitch, m_scaledFrame->data[0] + y * m_scaledFrame->linesize[0], rowBytes);
		}
	}
	buffer->unlock();
}

//============================================================================
// FFmpegVideoStream::frameNext
//============================================================================

void FFmpegVideoStream::frameNext()
{
	m_gotFrame = false;
	// Decode until we have our next video frame
	while (m_good && m_gotFrame == false)
		m_good = m_ffmpegFile->decodePacket();
}

//============================================================================
// FFmpegVideoStream::frameIndex
//============================================================================

Int FFmpegVideoStream::frameIndex()
{
	return m_ffmpegFile->getCurrentFrame();
}

//============================================================================
// FFmpegVideoStream::totalFrames
//============================================================================

Int	FFmpegVideoStream::frameCount()
{
	return m_ffmpegFile->getNumFrames();
}

//============================================================================
// FFmpegVideoStream::frameGoto
//============================================================================

void FFmpegVideoStream::frameGoto( Int index )
{
	m_ffmpegFile->seekFrame(index);
}

//============================================================================
// VideoStream::height
//============================================================================

Int		FFmpegVideoStream::height()
{
	return m_ffmpegFile->getHeight();
}

//============================================================================
// VideoStream::width
//============================================================================

Int		FFmpegVideoStream::width()
{
	return m_ffmpegFile->getWidth();
}


