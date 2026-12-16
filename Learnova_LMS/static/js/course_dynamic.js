
(() => {
  const dataNode = document.getElementById('course-data');
  const nav = document.getElementById('courseNav');
  if (!dataNode || !nav) return;

  let units = [];
  let initiallyCompleted = [];
  let initiallyPassedQuizzes = [];

  try {
    units = JSON.parse(dataNode.textContent || '[]');
    initiallyCompleted = JSON.parse(
      document.getElementById('completed-lessons')?.textContent || '[]'
    );
    initiallyPassedQuizzes = JSON.parse(
      document.getElementById('passed-quizzes')?.textContent || '[]'
    );
  } catch (error) {
    console.error('Course data could not be read', error);
  }

  const items = [];

  units.forEach(unit => {
    (unit.lessons || []).forEach(lesson =>
      items.push({ kind: 'lesson', id: `lesson-${lesson.id}`, unit, data: lesson })
    );
    (unit.quizzes || []).forEach(quiz =>
      items.push({ kind: 'quiz', id: `quiz-${quiz.id}`, unit, data: quiz })
    );
  });

  const $ = id => document.getElementById(id);

  const els = {
    title: $('pageTitle'),
    subtitle: $('pageSubtitle'),
    crumb: $('crumb'),
    count: $('itemCount'),
    videoCard: $('videoCard'),
    videoFrame: $('videoFrame'),
    videoPlayer: $('videoPlayer'),
    videoEmpty: $('videoEmpty'),
    duration: $('duration'),
    content: $('lessonContent'),
    quiz: $('quizPanel'),
    quizKicker: $('quizKicker'),
    quizForm: $('quizForm'),
    quizQuestions: $('quizQuestions'),
    quizResult: $('quizResult'),
    controls: $('lessonControls'),
    previous: $('previous'),
    next: $('next'),
    complete: $('complete'),
    progressText: $('progressText'),
    progressBar: $('progressBar')
  };

  const completed = new Set([
    ...initiallyCompleted.map(id => `lesson-${id}`),
    ...initiallyPassedQuizzes.map(id => `quiz-${id}`)
  ]);

  let currentIndex = -1;
  let submittingQuiz = false;

  const escapeHTML = value =>
    String(value ?? '').replace(/[&<>"']/g, char => ({
      '&': '&amp;', '<': '&lt;', '>': '&gt;',
      '"': '&quot;', "'": '&#39;'
    }[char]));

  function videoEmbed(rawUrl) {
    if (!rawUrl) return '';

    try {
      const parsed = new URL(String(rawUrl).trim());
      const host = parsed.hostname.toLowerCase().replace(/^www\./, '');
      let videoId = '';

      if (host === 'youtu.be') {
        videoId = parsed.pathname.split('/').filter(Boolean)[0] || '';
      } else if (
        ['youtube.com', 'm.youtube.com', 'music.youtube.com',
         'youtube-nocookie.com'].includes(host)
      ) {
        videoId = parsed.searchParams.get('v') || '';

        if (!videoId) {
          const parts = parsed.pathname.split('/').filter(Boolean);
          const marker = parts.findIndex(part =>
            ['embed', 'shorts', 'live', 'v'].includes(part.toLowerCase())
          );
          if (marker >= 0) videoId = parts[marker + 1] || '';
        }
      }

      if (videoId) {
        videoId = videoId.split(/[?&#/]/)[0];
        if (!/^[a-zA-Z0-9_-]{6,}$/.test(videoId)) return '';
        return `https://www.youtube-nocookie.com/embed/${videoId}?rel=0&playsinline=1`;
      }

      if (host === 'vimeo.com' || host === 'player.vimeo.com') {
        const id = parsed.pathname.split('/').filter(Boolean).pop();
        return id && /^\d+$/.test(id)
          ? `https://player.vimeo.com/video/${id}`
          : '';
      }

      if (/\.(mp4|webm|ogg)(\?.*)?$/i.test(parsed.pathname + parsed.search)) {
        return parsed.href;
      }

      return '';
    } catch {
      return '';
    }
  }

  function updateProgress() {
    // Each lesson and each passed quiz contributes one item.
    const total = items.length;
    const count = items.filter(item => completed.has(item.id)).length;
    const percent = total ? Math.round((count / total) * 100) : 0;

    if (els.progressText) {
      els.progressText.textContent = `${percent}%`;
    }

    // The track and fill are styled in course.css (theme aware); only the value is set here.
    const track = els.progressBar?.parentElement;

    if (track && els.progressBar) {
      track.setAttribute('role', 'progressbar');
      track.setAttribute('aria-valuemin', '0');
      track.setAttribute('aria-valuemax', '100');
      track.setAttribute('aria-valuenow', String(percent));
      track.setAttribute('aria-label', 'Course completion');
      els.progressBar.style.setProperty('--value', `${percent}%`);
    }
  }

  function updateNavigation() {
    nav.querySelectorAll('.lesson').forEach(button => {
      const id = button.dataset.id;
      button.classList.toggle('active', items[currentIndex]?.id === id);
      button.classList.toggle('completed', completed.has(id));

      if (items[currentIndex]?.id === id) button.setAttribute('aria-current', 'step');
      else button.removeAttribute('aria-current');
    });
  }

  // Restart the entrance animation when the visible item changes.
  function enter(...nodes) {
    nodes.forEach(node => {
      if (!node || node.hidden) return;
      node.classList.remove('is-entering');
      void node.offsetWidth;
      node.classList.add('is-entering');
    });
  }

  function renderLesson(item, index) {
    const lesson = item.data;
    const url = videoEmbed(lesson.video_url);
    const materials = Array.isArray(lesson.materials) ? lesson.materials : [];

    const uploadedVideo = materials.find(material =>
      String(material.file_type || '').toLowerCase() === 'video' ||
      /\.(mp4|webm)$/i.test(
        String(material.original_name || material.file_path || '')
      )
    );

    const hasVideo = Boolean(url || uploadedVideo);

    els.videoCard.hidden = !hasVideo;
    els.content.hidden = false;
    els.quiz.hidden = true;

    if (url) {
      els.videoFrame.hidden = false;
      els.videoFrame.src = url;

      if (els.videoPlayer) {
        els.videoPlayer.pause();
        els.videoPlayer.hidden = true;
        els.videoPlayer.removeAttribute('src');
        els.videoPlayer.load();
      }
    } else if (uploadedVideo && els.videoPlayer) {
      els.videoFrame.hidden = true;
      els.videoFrame.src = 'about:blank';
      els.videoPlayer.hidden = false;
      els.videoPlayer.src = `/lesson-material/${Number(uploadedVideo.id)}/file`;
      els.videoPlayer.load();
    } else {
      els.videoFrame.hidden = false;
      els.videoFrame.src = 'about:blank';

      if (els.videoPlayer) {
        els.videoPlayer.pause();
        els.videoPlayer.hidden = true;
        els.videoPlayer.removeAttribute('src');
      }
    }

    if (els.videoEmpty) {
      els.videoEmpty.style.display = hasVideo ? 'none' : 'grid';
    }

    els.duration.textContent = `LESSON ${index + 1}`;
    els.title.textContent = lesson.title || 'Lesson';
    els.subtitle.textContent =
      item.unit.description || 'Work through this lesson at your own pace.';
    els.crumb.textContent = lesson.title || 'Lesson';
    els.count.textContent = `Lesson ${index + 1} of ${items.length}`;

    const body = lesson.content || 'Your instructor has not added lesson notes yet.';

    const materialMarkup = materials.map(material => {
      const storedPath = String(material.file_path || '')
        .replace(/^\/+/, '')
        .replace(/^static\//i, '');

      const href = material.id
        ? `/lesson-material/${Number(material.id)}/file`
        : (storedPath ? `/static/${storedPath}` : '');

      const safeHref = escapeHTML(href);
      const originalName = String(
        material.original_name || material.title || 'Learning material'
      );
      const name = escapeHTML(originalName);
      const storedType = String(material.file_type || '').toLowerCase();
      const extension = (originalName.split('.').pop() || '').toLowerCase();

      const type = ['image', 'video'].includes(storedType)
        ? storedType
        : (
            ['png', 'jpg', 'jpeg', 'webp', 'gif'].includes(extension)
              ? 'image'
              : (
                  ['mp4', 'webm'].includes(extension)
                    ? 'video'
                    : storedType
                )
          );

      const isPdf = /\.pdf$/i.test(originalName) || type === 'pdf';

      if (!href) return '';

      if (type === 'image') {
        return `<figure class="lesson-material-image">
          <img src="${safeHref}" alt="${name}" loading="lazy">
          <figcaption>${name}</figcaption>
          <a href="${safeHref}" target="_blank" rel="noopener">Open image</a>
        </figure>`;
      }

      if (type === 'video') {
        return `<div class="lesson-material-video">
          <video controls preload="metadata"><source src="${safeHref}"></video>
          <p>${name}</p>
          <a href="${safeHref}" target="_blank" rel="noopener" download>Download video</a>
        </div>`;
      }

      if (isPdf) {
        return `
          <article class="lesson-material-file lesson-material-pdf">
            <div class="lesson-material-file-heading">
              <span class="file-name"><i class="file-ico pdf" aria-hidden="true"></i>${name}</span>
              <span class="lesson-material-actions">
                <a href="${safeHref}" target="_blank" rel="noopener">Open PDF</a>
                <a href="${safeHref}" download>Download</a>
              </span>
            </div>
            <iframe
              class="lesson-material-pdf-viewer"
              src="${safeHref}#toolbar=1&navpanes=0"
              title="PDF: ${name}"
              loading="lazy">
            </iframe>
          </article>`;
      }

      return `<div class="lesson-material-file">
        <a class="lesson-material-link" href="${safeHref}" target="_blank" rel="noopener">
          <i class="file-ico" aria-hidden="true"></i>${name} <span>Open</span>
        </a>
        <a href="${safeHref}" download>Download</a>
      </div>`;
    }).filter(Boolean).join('');

    els.content.innerHTML = `
      <h2>${escapeHTML(lesson.title || 'Lesson')}</h2>
      <div class="lesson-rich-text">${escapeHTML(body).replace(/\n/g, '<br>')}</div>
      ${materialMarkup ? `
        <section class="lesson-materials">
          <h3>Additional learning materials</h3>
          ${materialMarkup}
        </section>
      ` : ''}
      <div class="callout">
        <b>✦ Lesson activity</b>
        <p>Watch the lesson video, review the content and materials, and mark this lesson complete when you are ready.</p>
      </div>
    `;

    els.controls.hidden = false;
    els.complete.hidden = false;
    els.complete.textContent = completed.has(item.id)
      ? 'Completed ✓'
      : 'Mark as complete ✓';
    els.complete.disabled = completed.has(item.id);
    els.complete.classList.toggle('is-done', completed.has(item.id));
    enter(els.videoCard, els.content);
  }

  function renderQuiz(item) {
    const quiz = item.data;

    els.videoCard.hidden = true;
    els.content.hidden = true;
    els.quiz.hidden = false;

    els.title.textContent = quiz.title || 'Course quiz';
    els.subtitle.textContent = 'Test what you have learned in this unit.';
    els.crumb.textContent = quiz.title || 'Assessment';
    els.count.textContent = 'Assessment';
    els.quizKicker.textContent = `${item.unit.title || 'COURSE'} ASSESSMENT`;

    els.quizResult.hidden = true;
    els.quizResult.className = 'result';

    const questions = quiz.questions || [];

    els.quizQuestions.innerHTML = questions.map((question, index) => `
      <fieldset>
        <legend>${index + 1}. ${escapeHTML(question.question_text)}</legend>
        ${(question.options || []).map(option => `
          <label>
            <input
              type="radio"
              name="question_${question.id}"
              value="${Number(option.id)}"
              required>
            ${escapeHTML(option.option_text)}
          </label>
        `).join('')}
      </fieldset>
    `).join('') || '<p>This quiz has no questions yet.</p>';

    els.controls.hidden = false;
    els.complete.hidden = true;
    enter(els.quiz);
  }

  function show(index) {
    if (!items.length) {
      els.title.textContent = 'Course content is coming soon';
      els.subtitle.textContent =
        'The administrator has not added lessons or quizzes to this course yet.';
      els.count.textContent = '0 lessons';
      els.videoCard.hidden = true;
      els.content.hidden = false;
      els.quiz.hidden = true;
      els.controls.hidden = true;

      els.content.innerHTML = `
        <h2>Ready when you are</h2>
        <p>Course lessons, videos and quizzes will appear here as soon as they are added.</p>
      `;
      updateProgress();
      return;
    }

    currentIndex = Math.max(0, Math.min(index, items.length - 1));
    const item = items[currentIndex];

    if (item.kind === 'quiz') {
      renderQuiz(item);
    } else {
      renderLesson(item, currentIndex);
    }

    els.previous.disabled = currentIndex === 0;
    els.next.textContent = currentIndex === items.length - 1
      ? 'Finish course →'
      : 'Next lesson →';

    updateNavigation();
    updateProgress();
  }

  nav.addEventListener('click', event => {
    const button = event.target.closest('.lesson');
    if (!button) return;

    const index = items.findIndex(item => item.id === button.dataset.id);
    if (index >= 0) show(index);
  });

  els.previous.addEventListener('click', () => show(currentIndex - 1));

  els.next.addEventListener('click', () => {
    if (currentIndex < items.length - 1) {
      show(currentIndex + 1);
      return;
    }

    const parts = window.location.pathname.split('/').filter(Boolean);
    const courseSlug = parts[1];

    if (parts[0] !== 'course' || !courseSlug) {
      els.title.textContent = 'Could not finish course';
      els.subtitle.textContent =
        'Please return to your dashboard and open the course again.';
      return;
    }

    window.location.assign(`/course/${encodeURIComponent(courseSlug)}/completed`);
  });

  els.complete.addEventListener('click', async () => {
    const item = items[currentIndex];

    if (!item || item.kind !== 'lesson' || completed.has(item.id)) return;

    els.complete.disabled = true;
    els.complete.textContent = 'Saving...';

    try {
      const response = await fetch(`/api/lessons/${item.data.id}/complete`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'same-origin'
      });

      const result = await response.json();

      if (!response.ok || !result.ok) {
        throw new Error(
          result.message || result.error || 'Could not save progress.'
        );
      }

      completed.add(item.id);
      els.complete.textContent = 'Completed ✓';
      els.complete.classList.add('is-done');
      window.Learnova?.toast('Lesson marked complete');

      updateProgress();
      updateNavigation();
    } catch (error) {
      els.complete.disabled = false;
      els.complete.textContent = 'Try again ✓';
      els.quizResult.hidden = false;
      els.quizResult.className = 'result fail';
      els.quizResult.textContent =
        error.message || 'Could not save progress.';
    }
  });

  els.quizForm.addEventListener('submit', async event => {
    event.preventDefault();

    const item = items[currentIndex];

    if (!item || item.kind !== 'quiz' || submittingQuiz) return;

    const questions = item.data.questions || [];
    if (!questions.length) return;

    const form = new FormData(els.quizForm);
    const answers = {};

    questions.forEach(question => {
      answers[String(question.id)] = form.get(`question_${question.id}`);
    });

    submittingQuiz = true;

    const submitButton = els.quizForm.querySelector('button[type="submit"]');
    submitButton.disabled = true;
    submitButton.textContent = 'Submitting...';

    try {
      const response = await fetch(`/api/quizzes/${item.data.id}/submit`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'same-origin',
        body: JSON.stringify({ answers })
      });

      const result = await response.json();

      if (!response.ok || !result.ok) {
        throw new Error(
          result.message || result.error || 'Could not save quiz result.'
        );
      }

      els.quizResult.hidden = false;
      els.quizResult.className = `result ${result.passed ? '' : 'fail'}`;
      enter(els.quizResult);
      els.quizResult.textContent =
        `You scored ${result.score} out of ${result.total_points} (${result.percent}%). ` +
        (result.passed
          ? 'Excellent work! You passed this quiz.'
          : 'Review the lessons and try again.') +
        ' Your result has been saved.';

      if (result.passed) {
        completed.add(item.id);
        els.quizResult.textContent +=
          ' This assessment is now counted toward your course completion.';
      }

      updateNavigation();
      updateProgress();
    } catch (error) {
      els.quizResult.hidden = false;
      els.quizResult.className = 'result fail';
      els.quizResult.textContent =
        error.message || 'Could not save your quiz result.';
    } finally {
      submittingQuiz = false;
      submitButton.disabled = false;
      submitButton.textContent = 'Submit answers →';
    }
  });

  show(0);
})();
