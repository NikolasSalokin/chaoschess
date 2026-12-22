FROM node:20-alpine
WORKDIR /app
COPY package*.json ./
RUN npm ci --omit=dev
COPY relay.js ./
ENV PORT=8081
EXPOSE 8081
CMD ["node", "relay.js"]
