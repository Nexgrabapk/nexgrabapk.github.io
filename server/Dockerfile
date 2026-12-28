FROM python:3.11-slim
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg tor ca-certificates && rm -rf /var/lib/apt/lists/*
RUN useradd -m -u 1000 user
WORKDIR /home/user/app
COPY --chown=user requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt && pip install --no-cache-dir -U --pre "yt-dlp[default,curl-cffi]"
COPY --chown=user . .
RUN chmod +x start.sh
USER user
ENV PORT=7860
EXPOSE 7860
CMD ["./start.sh"]
