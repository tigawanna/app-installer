module core

import net.http
import os
import sync.stdatomic
import time

pub const user_agent = 'app-installer'

// Job is one install or update. The window reads its progress and can stop it
// while a worker thread does the work.
@[heap]
pub struct Job {
	report fn (done u64, total u64) = unsafe { nil }
mut:
	stopped i64
}

pub fn new_job(report fn (done u64, total u64)) &Job {
	return &Job{
		report: report
	}
}

pub fn (mut j Job) stop() {
	stdatomic.store_i64(&j.stopped, 1)
}

pub fn (j &Job) is_stopped() bool {
	return stdatomic.load_i64(&j.stopped) == 1
}

fn (j &Job) check() ! {
	if j.is_stopped() {
		return error('stopped')
	}
}

struct FileDownloader {
	job &Job
mut:
	file     os.File
	written  u64
	reported i64 // when progress was last reported, in milliseconds
}

fn (mut d FileDownloader) on_start(mut _ http.Request, path string) ! {
	d.file = os.create(path)!
}

fn (mut d FileDownloader) on_chunk(_ &http.Request, chunk []u8, _ u64, expected u64) ! {
	d.job.check()!
	d.file.write(chunk)!
	d.written += u64(chunk.len)
	// Ten reports a second look smooth; a fast download would make thousands.
	now := time.ticks()
	if d.job.report != unsafe { nil } && (now - d.reported >= 100 || d.written == expected) {
		d.reported = now
		d.job.report(d.written, expected)
	}
}

fn (mut d FileDownloader) on_finish(_ &http.Request, _ &http.Response) ! {
	d.file.close()
}

fn download(url string, path string, job &Job) ! {
	mut downloader := &FileDownloader{
		job: job
	}
	response := http.download_file_with_progress(url, path,
		downloader: downloader
		user_agent: user_agent
	) or {
		job.check()!
		return error('the download failed: ${err.msg()}')
	}
	if response.status_code != 200 {
		return error('the download failed: the server answered ${response.status_code}')
	}
}

fn fetch_text(url string) !string {
	response := http.fetch(url: url, user_agent: user_agent)!
	if response.status_code != 200 {
		return error('${os.base(url)} is missing from the release (${response.status_code})')
	}
	return response.body
}
