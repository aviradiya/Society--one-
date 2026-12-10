import { ValidationPipe } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { ConfigService } from '@nestjs/config';
import { AppModule } from './app.module';
import { PgExceptionFilter } from './common/pg-exception.filter';

async function bootstrap() {
  const app = await NestFactory.create(AppModule);
  const config = app.get(ConfigService);
  app.setGlobalPrefix(config.get<string>('API_PREFIX', 'api/v1'));
  app.enableCors({ origin: (config.get<string>('CORS_ORIGINS') || '').split(',').filter(Boolean) });
  app.useGlobalPipes(new ValidationPipe({ whitelist: true, forbidNonWhitelisted: true, transform: true }));
  // Duplicate / bad id / invalid value from the database → clear 4xx message instead of "Internal server error".
  app.useGlobalFilters(new PgExceptionFilter());
  await app.listen(config.get<number>('PORT', 3000));
}
bootstrap();
